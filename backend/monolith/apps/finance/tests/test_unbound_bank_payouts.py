"""A bank payout Stripe made for this operation, but which cannot be bound, is surfaced once.

Stripe can answer a bank payout create, a replay of its idempotency key, a
metadata search or a signed event with a `po_` payout that names this operation
but does not match what was instructed. Nothing may bind it, so recovery would
otherwise ask again forever while staff saw nothing. The payout gets one hold,
the operation stays unknown, and the unresolved work list, and so the staff
alert, shows it. Later answers add nothing, a fact a newer observation already
recorded is never touched, and no second bank payout is ever created.
"""

from __future__ import annotations

from dataclasses import replace
from datetime import timedelta

import pytest
from django.test import Client, override_settings
from django.utils import timezone

import apps.finance.payout_provider_events as provider_events
from apps.admin_panel import staff_alerts, worklist
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.finance.models import (
    FinanceHold,
    PayoutAttempt,
    PayoutProviderOperation,
    StripeDisbursement,
)
from apps.finance.payout_execution import PayoutBlocked, execute_payout
from apps.finance.payout_provider_events import handle_connect_payout_event
from apps.finance.payout_reconciliation import (
    apply_bank_payout_accepted,
    reconcile_payout,
)
from apps.notifications.models import OutboundMessage
from apps.parcels import tracking

from .payout_execution_harness import (
    CONNECTED,
    H3_SETTINGS,
    FakeConnect,
    authorise_auto_stripe,
    build_stripe_payout,
    timeout,
)
from .test_money_m5_m6_payout_execution import (
    plan_and_commit_bank_payout,
    stripe_already_created_bank_payout,
)

pytestmark = pytest.mark.django_db

MISMATCH = "bank_payout_identity_mismatch"


@pytest.fixture
def world():
    with override_settings(**H3_SETTINGS):
        authorise_auto_stripe(True)
        yield build_stripe_payout()


def misdirected(gateway):
    """Stripe's payout under this operation's key names another bank account."""

    create = gateway.create_bank_payout

    def create_elsewhere(**kwargs):
        snapshot = replace(create(**kwargs), destination="ba_else")
        gateway.payouts[kwargs["idempotency_key"]] = snapshot
        return snapshot

    gateway.create_bank_payout = create_elsewhere
    return gateway


def event_naming(operation, gateway):
    [snapshot] = gateway.payouts.values()
    return {
        "data": {
            "object": {
                "id": snapshot.payout_id,
                "object": "payout",
                "metadata": {"shiptrip_operation": str(operation.public_reference)},
            }
        }
    }


def unbound_state(payout):
    payout.refresh_from_db()
    operation = PayoutProviderOperation.objects.get(kind="bank_payout_create")
    disbursement = StripeDisbursement.objects.get()
    return (
        payout.status,
        payout.state_version,
        payout.events.count(),
        payout.attempts.get().status,
        operation.status,
        operation.provider_object_id,
        operation.failure_code,
        operation.last_request_at,
        disbursement.status,
        disbursement.provider_payout_id,
        disbursement.allocations.get().active,
        list(FinanceHold.objects.filter(payout=payout).values_list("pk", "reason_code", "cleared_at")),
    )


@override_settings(
    STORAGES={
        "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
        "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
    }
)
@pytest.mark.parametrize("arrival", ["response", "search", "event"])
def test_an_answer_that_cannot_be_bound_is_held_once_and_shown_to_staff(
    world, monkeypatch, arrival
):
    scenario, payout, _, _ = world
    gateway = misdirected(FakeConnect())
    monkeypatch.setattr(provider_events, "get_connect_gateway", lambda: gateway)
    execute_payout(payout.pk, gateway=gateway)  # the Transfer is accepted
    if arrival == "response":
        note = execute_payout(payout.pk, gateway=gateway)
    else:
        # The POST reached Stripe and its answer was lost on the way back.
        disbursement, operation = plan_and_commit_bank_payout(payout, gateway)
        stripe_already_created_bank_payout(gateway, operation, disbursement, payout)
        note = (
            reconcile_payout(payout.pk, gateway=gateway)
            if arrival == "search"
            else handle_connect_payout_event(event_naming(operation, gateway), CONNECTED)
        )
    assert MISMATCH in note

    state = unbound_state(payout)
    operation = PayoutProviderOperation.objects.get(kind="bank_payout_create")
    assert (operation.status, operation.provider_object_id) == ("unknown", "")
    assert operation.failure_code == "bank_payout_binding_mismatch"
    assert StripeDisbursement.objects.get().status == StripeDisbursement.Status.UNKNOWN
    assert StripeDisbursement.objects.get().allocations.get().active
    assert payout.attempts.get().status == PayoutAttempt.Status.ACCEPTED
    assert payout.status == "processing"
    [hold] = FinanceHold.objects.filter(payout=payout)
    assert (hold.reason_code, hold.cleared_at) == ("bank_payout_binding_mismatch", None)

    # On the unresolved work list, its console page and the urgent staff email.
    now = timezone.now()
    item = worklist.work_item("unresolved_payouts", scenario.admin, now=now)
    assert [row.pk for row in worklist.rows("unresolved_payouts", scenario.admin)] == [payout.pk]
    client = Client()
    staff_login(client, scenario.admin)
    assert tracking.for_deal(payout.deal) in client.get(item.url).content.decode()
    later = now + timedelta(minutes=31)
    assert worklist.work_item("unresolved_payouts", scenario.admin, now=later).severity == worklist.URGENT
    staff_alerts.run_due(later)
    [urgent] = [
        message
        for message in OutboundMessage.objects.filter(
            kind=OutboundMessage.Kind.STAFF_ALERT, recipient_user_id=scenario.admin.pk
        )
        if not message.context["summary"]
    ]
    [entry] = [i for i in urgent.context["items"] if i["title"] == "Unresolved payout operations"]
    assert entry["count"] == 1

    # The executor stops before Stripe, and every later answer adds nothing.
    for _ in range(2):
        with pytest.raises(PayoutBlocked) as caught:
            execute_payout(payout.pk, gateway=gateway)
        assert caught.value.code == "finance_hold_active"
        assert MISMATCH in reconcile_payout(payout.pk, gateway=gateway)
        assert handle_connect_payout_event(event_naming(operation, gateway), CONNECTED) == MISMATCH
    assert unbound_state(payout) == state
    assert len(gateway.names("create_bank_payout")) == 1
    assert len(gateway.payouts) == 1


def test_a_replay_that_cannot_be_bound_is_held_and_keeps_its_unknown_clock(world):
    _, payout, _, _ = world
    gateway = misdirected(FakeConnect())
    execute_payout(payout.pk, gateway=gateway)
    create = gateway.create_bank_payout

    def created_then_lost(**kwargs):
        create(**kwargs)
        raise timeout()

    gateway.create_bank_payout = created_then_lost
    execute_payout(payout.pk, gateway=gateway)
    gateway.create_bank_payout = create
    before = unbound_state(payout)
    assert PayoutProviderOperation.objects.get(kind="bank_payout_create").status == "unknown"

    assert execute_payout(payout.pk, gateway=gateway) == MISMATCH

    # Only the hold is new: the operation keeps the time and reason it became unknown.
    after = unbound_state(payout)
    assert after[:-1] == before[:-1]
    assert [row[1:] for row in after[-1]] == [("bank_payout_binding_mismatch", None)]
    with pytest.raises(PayoutBlocked):
        execute_payout(payout.pk, gateway=gateway)
    assert unbound_state(payout) == after
    calls = gateway.names("create_bank_payout")
    assert len(calls) == 2  # the lost POST and one replay of its key
    assert len({call.kwargs["idempotency_key"] for call in calls}) == 1
    assert len(gateway.payouts) == 1


def test_a_matching_answer_binds_and_settles_and_late_answers_change_nothing(world):
    scenario, payout, _, _ = world
    gateway = FakeConnect()
    execute_payout(payout.pk, gateway=gateway)
    disbursement, operation = plan_and_commit_bank_payout(payout, gateway)
    answer = stripe_already_created_bank_payout(gateway, operation, disbursement, payout)
    elsewhere = replace(answer, destination="ba_else")

    # `operation` still reads committed and unbound, like a late HTTP response.
    assert apply_bank_payout_accepted(operation, disbursement, answer) == "bank_payout_observed"
    assert apply_bank_payout_accepted(operation, disbursement, elsewhere) == MISMATCH
    gateway.payout_status = "paid"
    reconcile_payout(payout.pk, gateway=gateway)
    payout.refresh_from_db()
    version, events = payout.state_version, payout.events.count()
    for late in (answer, elsewhere):
        assert (
            apply_bank_payout_accepted(operation, disbursement, late)
            == "superseded_by_newer_observation"
        )

    operation.refresh_from_db()
    disbursement.refresh_from_db()
    payout.refresh_from_db()
    assert (operation.status, operation.provider_object_id) == ("accepted", answer.payout_id)
    assert disbursement.status == payout.status == "paid"
    assert (payout.state_version, payout.events.count()) == (version, events)
    assert not FinanceHold.objects.filter(payout=payout).exists()
    assert not worklist.rows("unresolved_payouts", scenario.admin).exists()
    assert len(gateway.names("create_bank_payout")) == 1
