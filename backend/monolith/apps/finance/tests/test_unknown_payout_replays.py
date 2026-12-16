"""A replay that does not reach Stripe's answer keeps a payout operation unknown.

A Transfer or bank payout whose answer was lost may already exist at Stripe.
Replaying its idempotency key is how the executor learns what happened, so only
Stripe refusing that same request may release the reservation. Refused
credentials, a missing key, a wrong mode, another platform's key, or a refused
identity read before the request say nothing about the first request: the
operation stays unknown, the job waits without spending its retries, staff
cannot retry the payout, and the work list shows it until a replay settles it.

The errors are the ones the real Connect adapter raises for each case, driven
through its own transport, so the classification under test is the adapter's
and the executor's together.
"""

from __future__ import annotations

import json
from datetime import timedelta

import pytest
from django.test import Client, override_settings
from django.urls import reverse
from django.utils import timezone

import apps.finance.payout_execution as execution
from apps.admin_panel import staff_alerts, worklist
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.finance.jobs import run_job
from apps.finance.models import (
    PayoutAttempt,
    PayoutFundingAllocation,
    PayoutProviderOperation,
    ScheduledJob,
    StripeDisbursement,
    StripeDisbursementAllocation,
)
from apps.finance.payout_execution import (
    PayoutBlocked,
    PayoutDeferred,
    admin_flag_unresolved_operation,
    admin_retry_bank_payout,
    execute_payout,
)
from apps.finance.providers.base import (
    ProviderCheckoutRejected,
    ProviderConfigurationInvalid,
    ProviderError,
    ProviderNotConfigured,
)
from apps.finance.providers.stripe_connect import (
    ConnectPlatformMismatch,
    StripeConnectGateway,
)
from apps.notifications.models import OutboundMessage
from apps.parcels import tracking

from .factories import claim
from .payout_execution_harness import (
    BANK,
    CONNECTED,
    H3_SETTINGS,
    PLATFORM,
    FakeConnect,
    authorise_auto_stripe,
    build_stripe_payout,
    timeout,
)
from .test_phase8fh2_adapter import FakeResponse, FakeSession

pytestmark = pytest.mark.django_db

#: The gateway method and the operation kind of each stage.
STAGES = {
    "transfer": ("create_transfer", "transfer_create"),
    "bank": ("create_bank_payout", "bank_payout_create"),
}

#: What the adapter raises when the replay cannot reach Stripe's answer.
NOT_AN_ANSWER = {
    "401": (ProviderNotConfigured, "401"),
    "403": (ProviderNotConfigured, "403"),
    "missing_key": (ProviderNotConfigured, ""),
    "wrong_mode": (ProviderConfigurationInvalid, ""),
    "platform_mismatch": (ConnectPlatformMismatch, "platform_account_mismatch"),
    "identity_read_refused": (ProviderNotConfigured, "resource_missing"),
}


def _stripe_error(code):
    return {"error": {"type": "invalid_request_error", "code": code, "message": code}}


#: (secret key, LIVE deployment, scripted transport) for each case.
ADAPTER_CASES = {
    "401": ("sk_test_h3", False, [FakeResponse(401, _stripe_error("api_key_expired"))]),
    "403": ("sk_test_h3", False, [FakeResponse(403, _stripe_error("secret_key_required"))]),
    "missing_key": ("", False, []),
    # A LIVE key in a TEST deployment is refused before any request.
    "wrong_mode": ("sk_live_h3", False, []),
    # LIVE money instructions first re-read the platform's identity.
    "platform_mismatch": ("sk_live_h3", True, [FakeResponse(body={"id": "acct_someone_else"})]),
    "identity_read_refused": ("sk_live_h3", True, [FakeResponse(404, _stripe_error("resource_missing"))]),
    "declined": ("sk_test_h3", False, [FakeResponse(400, _stripe_error("balance_insufficient"))]),
}


def adapter_error(stage, case) -> ProviderError:
    """What the real Connect adapter raises for `case` on this stage's POST."""

    key, live, answers = ADAPTER_CASES[case]
    session = FakeSession(*answers)
    with override_settings(PAYMENTS_ENVIRONMENT="live" if live else "test"):
        client = StripeConnectGateway(
            secret_key=key,
            api_base="https://api.stripe.test",
            platform_account_id=PLATFORM,
            session=session,
        )
        with pytest.raises(ProviderError) as caught:
            if stage == "transfer":
                client.create_transfer(
                    amount_minor=6000,
                    destination=CONNECTED,
                    source_transaction="ch_replay",
                    transfer_group="shiptrip_payout_replay",
                    idempotency_key="tr:replay",
                    metadata={},
                )
            else:
                client.create_bank_payout(
                    account_id=CONNECTED,
                    amount_minor=6000,
                    destination=BANK,
                    idempotency_key="po:replay",
                    metadata={},
                )
    if live:
        # Only the identity read went out: the money instruction never did.
        assert [call["method"] for call in session.calls] == ["GET"]
    return caught.value


@pytest.fixture
def world():
    with override_settings(**H3_SETTINGS):
        authorise_auto_stripe(True)
        yield build_stripe_payout()


def to_unknown(payout, gateway, stage):
    """Stripe creates this stage's object and the answer is lost on the way back."""

    method, kind = STAGES[stage]
    if stage == "bank":
        execute_payout(payout.pk, gateway=gateway)  # the Transfer is accepted
    original = getattr(gateway, method)

    def created_then_lost(**kwargs):
        original(**kwargs)
        raise timeout()

    setattr(gateway, method, created_then_lost)
    execute_payout(payout.pk, gateway=gateway)
    setattr(gateway, method, original)
    operation = PayoutProviderOperation.objects.get(kind=kind)
    assert operation.status == "unknown"
    return operation


def unresolved_count(admin, **kwargs) -> int:
    return worklist.work_item("unresolved_payouts", admin, **kwargs).count


@pytest.mark.parametrize("case", NOT_AN_ANSWER)
@pytest.mark.parametrize("stage", STAGES)
def test_a_replay_that_gets_no_answer_keeps_the_operation_unknown(world, stage, case):
    scenario, payout, _, _ = world
    method, _ = STAGES[stage]
    gateway = FakeConnect()
    operation = to_unknown(payout, gateway, stage)
    error = adapter_error(stage, case)
    assert (type(error), error.provider_code) == NOT_AN_ANSWER[case]
    gateway.fail[method] = error

    with pytest.raises(PayoutDeferred) as caught:
        execute_payout(payout.pk, gateway=gateway)
    assert caught.value.code == f"recover_{error.code}"

    operation.refresh_from_db()
    payout.refresh_from_db()
    assert operation.status == "unknown"
    assert payout.status == "processing" and payout.block_reason == ""
    assert PayoutFundingAllocation.objects.filter(release__isnull=True).count() == 1
    if stage == "transfer":
        assert payout.attempts.get().status == PayoutAttempt.Status.UNKNOWN
    else:
        assert payout.attempts.get().status == PayoutAttempt.Status.ACCEPTED
        assert StripeDisbursement.objects.get().status == StripeDisbursement.Status.UNKNOWN
        assert StripeDisbursementAllocation.objects.filter(active=True).count() == 1
    with pytest.raises(PayoutBlocked):
        admin_retry_bank_payout(
            actor=scenario.admin,
            payout_id=payout.pk,
            expected_state_version=payout.state_version,
            reason="Stripe keys fixed",
        )
    assert unresolved_count(scenario.admin) == 1

    # Once Stripe answers, the same key returns what the first request made.
    execute_payout(payout.pk, gateway=gateway)
    operation.refresh_from_db()
    assert operation.status == "accepted"
    assert len({call.kwargs["idempotency_key"] for call in gateway.names(method)}) == 1
    assert len(gateway.transfers) == 1
    assert len(gateway.payouts) == (1 if stage == "bank" else 0)
    assert unresolved_count(scenario.admin) == 0


@pytest.mark.parametrize("stage", STAGES)
def test_stripe_refusing_the_replayed_request_still_releases_it(world, stage):
    _, payout, _, _ = world
    method, kind = STAGES[stage]
    gateway = FakeConnect()
    if stage == "bank":
        execute_payout(payout.pk, gateway=gateway)
    # The request never arrived, so Stripe has nothing stored under its key.
    gateway.fail[method] = timeout()
    execute_payout(payout.pk, gateway=gateway)
    operation = PayoutProviderOperation.objects.get(kind=kind)
    assert operation.status == "unknown"

    error = adapter_error(stage, "declined")
    assert type(error) is ProviderCheckoutRejected
    gateway.fail[method] = error
    note = execute_payout(payout.pk, gateway=gateway)

    assert note == f"{'transfer' if stage == 'transfer' else 'bank_payout'}_rejected:balance_insufficient"
    operation.refresh_from_db()
    payout.refresh_from_db()
    assert operation.status == "failed" and payout.status == "failed"
    if stage == "transfer":
        assert not PayoutFundingAllocation.objects.filter(release__isnull=True).exists()
    else:
        assert StripeDisbursement.objects.get().status == StripeDisbursement.Status.FAILED
        assert not StripeDisbursementAllocation.objects.filter(active=True).exists()
        assert payout.block_reason == "bank_payout_rejected"


def test_the_job_waits_without_spending_its_retries(world, monkeypatch):
    _, payout, _, _ = world
    gateway = FakeConnect()
    to_unknown(payout, gateway, "transfer")
    gateway.fail["create_transfer"] = adapter_error("transfer", "401")
    monkeypatch.setattr(execution, "get_connect_gateway", lambda **kwargs: gateway)
    job = ScheduledJob.objects.create(
        key=f"payout_execute:{payout.pk}",
        kind=ScheduledJob.Kind.PAYOUT_EXECUTE,
        payload={"payout_id": payout.pk},
        run_at=timezone.now(),
    )

    assert run_job(claim(job)) == "deferred"
    job.refresh_from_db()
    assert job.status == ScheduledJob.Status.PENDING and job.attempts == 0
    assert job.last_result == "deferred:recover_provider_not_configured"
    assert len(gateway.names("create_transfer")) == 2


@override_settings(
    STORAGES={
        "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
        "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
    }
)
def test_staff_see_the_payout_and_are_emailed_once_recovery_is_stuck(world):
    scenario, payout, _, _ = world
    to_unknown(payout, FakeConnect(), "transfer")
    number = tracking.for_deal(payout.deal)

    now = timezone.now()
    item = worklist.work_item("unresolved_payouts", scenario.admin, now=now)
    assert (item.count, item.severity) == (1, worklist.TODAY)
    assert [row.pk for row in worklist.rows("unresolved_payouts", scenario.admin)] == [payout.pk]
    client = Client()
    staff_login(client, scenario.admin)
    assert number in client.get(item.url).content.decode()
    assert item.url == reverse("admin_console:payouts") + "?unresolved=1"

    later = now + timedelta(minutes=31)
    assert unresolved_count(scenario.admin, now=later) == 1
    assert worklist.work_item("unresolved_payouts", scenario.admin, now=later).severity == worklist.URGENT
    staff_alerts.run_due(later)
    messages = list(
        OutboundMessage.objects.filter(
            kind=OutboundMessage.Kind.STAFF_ALERT, recipient_user_id=scenario.admin.pk
        )
    )
    [urgent] = [message for message in messages if not message.context["summary"]]
    [entry] = [i for i in urgent.context["items"] if i["title"] == "Unresolved payout operations"]
    assert entry["count"] == 1
    # Queue names and counts only: nothing that names a member or a record.
    text = json.dumps([message.context for message in messages])
    for private in (number, str(payout.public_reference), payout.traveler.email):
        assert private not in text


@override_settings(
    STORAGES={
        "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
        "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
    }
)
def test_a_request_that_crashed_under_a_hold_stays_on_the_work_list(world):
    scenario, payout, _, _ = world
    gateway = FakeConnect()
    gateway.fail["create_transfer"] = RuntimeError("worker killed mid-request")
    with pytest.raises(RuntimeError):
        execute_payout(payout.pk, gateway=gateway)
    operation = PayoutProviderOperation.objects.get(kind="transfer_create")
    assert operation.status == "committed"
    number = tracking.for_deal(payout.deal)
    client = Client()
    staff_login(client, scenario.admin)
    url = worklist.work_item("unresolved_payouts", scenario.admin).url

    # Inside its lease the request may still be answered: not listed.
    assert unresolved_count(scenario.admin) == 0
    assert number not in client.get(url).content.decode()

    # A hold stops the run before an expired lease is turned `unknown`.
    admin_flag_unresolved_operation(
        actor=scenario.admin, payout_id=payout.pk, reason="operation_under_review"
    )
    PayoutProviderOperation.objects.filter(pk=operation.pk).update(
        retry_after=timezone.now() - timedelta(seconds=1)
    )
    with pytest.raises(PayoutBlocked):
        execute_payout(payout.pk, gateway=gateway)
    operation.refresh_from_db()
    assert operation.status == "committed"

    assert unresolved_count(scenario.admin) == 1
    [row] = worklist.rows("unresolved_payouts", scenario.admin)
    assert (row.pk, row.waiting_since) == (payout.pk, operation.last_request_at)
    assert number in client.get(url).content.decode()
    assert gateway.names("create_transfer") and not gateway.transfers
