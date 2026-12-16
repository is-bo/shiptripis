"""Reassigning an owed payout needs independent member and Finance decisions."""

from datetime import timedelta
from unittest.mock import Mock
from uuid import uuid4

import pytest
from django.core.exceptions import PermissionDenied, ValidationError
from django.test import override_settings
from django.utils import timezone
from rest_framework.test import APIClient

from apps.admin_panel.models import AdminAuditLog
from apps.finance import payout_execution as execution
from apps.finance.models import Payout, ScheduledJob, StripePayoutAccount
from apps.finance.payout_accounts import _bind, retire_account
from apps.finance.payout_destination import (
    approve_change,
    confirm_change,
    destination_change,
    review_change,
)
from apps.finance.payout_domain import confirm_instruction
from apps.finance.providers.base import ProviderNotConfigured, ProviderUnavailable
from .test_phase8fh2_accounts import ready_snapshot

from .payout_execution_harness import (
    H3_SETTINGS,
    FakeConnect,
    authorise_auto_stripe,
    build_stripe_payout,
)

pytestmark = pytest.mark.django_db


@pytest.fixture(autouse=True)
def enabled():
    with override_settings(**H3_SETTINGS):
        yield


def replace_account(scenario, payout, old, provider_account_id="acct_newDestination9876"):
    retire_account(
        actor=scenario.admin, account_id=old.pk, reason="New country declaration"
    )
    account = StripePayoutAccount.objects.get(pk=old.pk)
    account.pk = None
    account.public_reference = uuid4()
    account.provider_account_id = provider_account_id
    account.creation_operation_key = f"replacement:{provider_account_id}"
    account.external_account_id = "ba_newDestination4321"
    account.active = True
    account.status, account.status_reason = "ready", ""
    account.readiness_checked_at = timezone.now()
    account.save(force_insert=True)
    method = payout.active_instruction_version.method
    method.refresh_from_db()
    _bind(method, account, "FR")
    payout.refresh_from_db()
    return account


def replacement():
    authorise_auto_stripe(True)
    scenario, payout, old, _ = build_stripe_payout()
    return scenario, payout, old, replace_account(scenario, payout, old)


def confirm(scenario, payout):
    return confirm_instruction(
        actor=scenario.traveler,
        payout_id=payout.pk,
        new_version_id=payout.active_instruction_version.method.current_version_id,
        expected_state_version=payout.state_version,
    )


def approve(scenario, payout, confirmation):
    return approve_change(
        actor=scenario.admin,
        payout_id=payout.pk,
        confirmation_reference=confirmation.public_reference,
        reason="Reviewed retirement",
    )


def test_member_then_finance_keeps_funding_and_resumes_once():
    scenario, payout, old, account = replacement()
    original = (
        payout.method_version_id,
        payout.stripe_account_id,
        payout.amount_eur_cents,
        payout.payout_currency,
        payout.payout_amount_minor,
        payout.fx_rate_micros,
        payout.funding_attempt_id,
        payout.eligible_at,
    )
    url = f"/api/payouts/{payout.public_reference}"
    client = APIClient()
    client.force_authenticate(scenario.traveler)
    data = client.get(url).data
    assert "acct_" not in str(data) and "ba_" not in str(data)
    change = data["destination_change"]
    assert change["masked_destination"] == "FR •••• 9876" and not change["confirmed"]
    assert review_change(payout) is None
    body = {key: change[key] for key in ("version_id", "expected_state_version")}
    for _ in range(2):
        response = client.post(url + "/confirm-destination", body, format="json")
        assert response.status_code == 200, response.data
        assert response.data["destination_change"]["confirmed"]
    confirmation = payout.instruction_confirmations.get()
    assert review_change(payout)["confirmation_reference"] == str(
        confirmation.public_reference
    )
    assert payout.instruction_amendments.count() == 0
    key = f"payout_execute:{payout.pk}"
    ScheduledJob.objects.update_or_create(
        key=key,
        defaults=dict(
            kind="payout_execute",
            status="succeeded",
            run_at=timezone.now(),
            payload={"payout_id": payout.pk},
        ),
    )
    approve(scenario, payout, confirmation)
    payout.refresh_from_db()
    assert payout.active_instruction_version.stripe_account_id == account.pk
    assert payout.status == "eligible" and not payout.block_reason
    assert original == (
        payout.method_version_id,
        payout.stripe_account_id,
        payout.amount_eur_cents,
        payout.payout_currency,
        payout.payout_amount_minor,
        payout.fx_rate_micros,
        payout.funding_attempt_id,
        payout.eligible_at,
    )
    assert ScheduledJob.objects.get(key=key).status == "pending"
    assert not payout.attempts.exists()
    audit = AdminAuditLog.objects.get(action="payout.instruction_amended")
    assert audit.reason == "Reviewed retirement" and audit.actor_id == scenario.admin.pk
    assert "acct_" not in str(audit.before) + str(audit.after)
    assert audit.before != audit.after
    with pytest.raises(ValidationError):
        approve(scenario, payout, confirmation)
    assert payout.instruction_amendments.count() == 1
    assert "destination_change" not in client.get(url).data
    assert (
        client.post(url + "/confirm-destination", body, format="json").status_code
        == 409
    )


def test_only_current_confirmed_version_is_reviewable():
    scenario, payout, _, account = replacement()
    url = f"/api/payouts/{payout.public_reference}/confirm-destination"
    data = destination_change(payout)
    body = {key: data[key] for key in ("version_id", "expected_state_version")}
    client = APIClient()
    client.force_authenticate(scenario.outsider)
    assert client.post(url, body, format="json").status_code in (403, 404)
    client.force_authenticate(scenario.traveler)
    for changes in (
        {"version_id": str(uuid4())},
        {"expected_state_version": payout.state_version + 1},
    ):
        assert client.post(url, {**body, **changes}, format="json").status_code == 409
    assert not payout.instruction_confirmations.exists()
    with pytest.raises(ValidationError):
        approve_change(
            actor=scenario.admin,
            payout_id=payout.pk,
            confirmation_reference=uuid4(),
            reason="No consent",
        )
    confirmation = confirm(scenario, payout)
    for actor in (scenario.outsider, scenario.sender, scenario.traveler):
        with pytest.raises(PermissionDenied):
            approve_change(
                actor=actor,
                payout_id=payout.pk,
                confirmation_reference=confirmation.public_reference,
                reason="Wrong reviewer",
            )
    with pytest.raises(ValidationError):
        approve_change(
            actor=scenario.admin,
            payout_id=payout.pk,
            confirmation_reference=confirmation.public_reference,
            reason="   ",
        )
    account.payouts_enabled = False
    account.save(update_fields=["payouts_enabled"])
    with pytest.raises(ValidationError):
        approve(scenario, payout, confirmation)
    assert not payout.instruction_amendments.exists()


@pytest.mark.parametrize(
    "fields",
    [
        {"status": "paid", "provider_payout_id": "po_paid_fixture"},
        {"status": "cancelled"},
        {"status": "processing"},
        {"status": "sent"},
        {"status": "frozen"},
        {"status": "failed"},
        {"status": "blocked", "block_reason": "funding_route_unavailable"},
    ],
)
def test_never_moves_terminal_or_independently_blocked_payouts(fields):
    scenario, payout, _, _ = replacement()
    confirmation = confirm(scenario, payout)
    if fields["status"] == "paid":
        fields = {**fields, "paid_at": timezone.now()}
    Payout.objects.filter(pk=payout.pk).update(**fields)
    payout.refresh_from_db()
    assert destination_change(payout) is None
    with pytest.raises(ValidationError):
        confirm(scenario, payout)
    with pytest.raises(ValidationError):
        approve(scenario, payout, confirmation)
    assert not payout.instruction_amendments.exists()


def test_hold_even_if_later_cleared_invalidates_decision():
    from apps.finance.payout_domain import open_hold, clear_hold

    scenario, payout, _, _ = replacement()
    confirmation = confirm(scenario, payout)
    hold = open_hold(
        actor=scenario.admin,
        payout_id=payout.pk,
        kind="manual",
        reason_code="check",
        source_reference="destination-test",
    )
    with pytest.raises(ValidationError):
        approve(scenario, payout, confirmation)
    clear_hold(
        actor=scenario.admin,
        payout_id=payout.pk,
        hold_id=hold.pk,
        expected_generation=hold.generation,
        reason="Destination checked",
    )
    with pytest.raises(ValidationError):
        approve(scenario, payout, confirmation)
    assert not payout.instruction_amendments.exists()


def test_same_environment_and_fresh_check_are_required(monkeypatch):
    gateway = Mock()
    gateway.retrieve_account.side_effect = ProviderUnavailable("Offline")
    monkeypatch.setattr("apps.finance.payout_accounts.get_connect_gateway", lambda: gateway)

    scenario, payout, _, account = replacement()
    confirmation = confirm(scenario, payout)
    # The database forbids editing an account's provider identity.
    for setting in (
        {"STRIPE_CONNECT_PLATFORM_ACCOUNT_ID": "different"},
        {"STRIPE_CONNECT_EXPECTED_MODE": "live"},
    ):
        with override_settings(**setting), pytest.raises(ValidationError):
            approve(scenario, payout, confirmation)
    for field, value in [
        ("active", False),
        ("readiness_checked_at", timezone.now() - timedelta(hours=1)),
    ]:
        StripePayoutAccount.objects.filter(pk=account.pk).update(**{field: value})
        with pytest.raises(ValidationError):
            approve(scenario, payout, confirmation)
        StripePayoutAccount.objects.filter(pk=account.pk).update(
            **{field: getattr(account, field)}
        )
    gateway.retrieve_account.assert_called_once_with(account.provider_account_id)
    assert not payout.instruction_amendments.exists()


def test_daily_recheck_preserves_consent_and_approval_refreshes_readiness(monkeypatch):
    scenario, payout, _, account = replacement()
    execution._block(payout, reason="account_missing")
    payout.refresh_from_db()
    confirmation = confirm(scenario, payout)
    yesterday = timezone.now() - timedelta(days=1)
    StripePayoutAccount.objects.filter(pk=account.pk).update(readiness_checked_at=yesterday)
    Payout.objects.filter(pk=payout.pk).update(next_action_at=yesterday)
    with pytest.raises(execution.PayoutBlocked) as blocked:
        execution.execute_payout(payout.pk, gateway=FakeConnect())
    assert blocked.value.code == "account_missing"
    payout.refresh_from_db()
    assert payout.state_version == confirmation.expected_state_version + 2
    assert destination_change(payout)["confirmed"]
    details = review_change(payout)
    assert details["confirmation_reference"] == str(confirmation.public_reference)
    assert details["needs_refresh"] and details["confirmed_at"] == confirmation.confirmed_at
    gateway = Mock()
    gateway.retrieve_account.return_value = ready_snapshot(
        account_id=account.provider_account_id, eur_bank_account_id=account.external_account_id
    )
    monkeypatch.setattr("apps.finance.payout_accounts.get_connect_gateway", lambda: gateway)
    approve(scenario, payout, confirmation)
    gateway.retrieve_account.assert_called_once_with(account.provider_account_id)
    account.refresh_from_db()
    payout.refresh_from_db()
    assert account.readiness_checked_at > yesterday
    assert payout.active_instruction_version.stripe_account_id == account.pk
    amendment = payout.instruction_amendments.get()
    assert amendment.confirmed_at == confirmation.confirmed_at
    assert amendment.expected_state_version == confirmation.expected_state_version + 2


@pytest.mark.parametrize("change", ["bank", "disabled", "other_account", "hold"])
def test_approval_revalidates_after_readiness_refresh(monkeypatch, change):
    from apps.finance.payout_domain import open_hold

    scenario, payout, old, account = replacement()
    confirmation = confirm(scenario, payout)
    StripePayoutAccount.objects.filter(pk=account.pk).update(
        readiness_checked_at=timezone.now() - timedelta(minutes=16)
    )

    def retrieve(account_id):
        if change == "hold":
            open_hold(actor=scenario.admin, payout_id=payout.pk, kind="manual",
                      reason_code="check", source_reference="refresh")
        return ready_snapshot(
            account_id="acct_other" if change == "other_account" else account_id,
            eur_bank_account_id="ba_other" if change == "bank" else account.external_account_id,
            payouts_enabled=change != "disabled",
        )

    gateway = Mock()
    gateway.retrieve_account.side_effect = retrieve
    monkeypatch.setattr("apps.finance.payout_accounts.get_connect_gateway", lambda: gateway)
    with pytest.raises(ValidationError):
        approve(scenario, payout, confirmation)
    gateway.retrieve_account.assert_called_once()
    payout.refresh_from_db()
    assert payout.active_instruction_version.stripe_account_id == old.pk
    assert not payout.instruction_amendments.exists()
    assert not AdminAuditLog.objects.filter(action="payout.instruction_amended").exists()


def stale(account):
    checked = timezone.now() - timedelta(minutes=16)
    StripePayoutAccount.objects.filter(pk=account.pk).update(readiness_checked_at=checked)
    return checked


def provider(monkeypatch, retrieve):
    gateway = Mock()
    gateway.retrieve_account.side_effect = retrieve
    monkeypatch.setattr("apps.finance.payout_accounts.get_connect_gateway", lambda: gateway)
    return gateway


def member(user, payout):
    client = APIClient()
    client.force_authenticate(user)
    return client, f"/api/payouts/{payout.public_reference}"


def shown(client, url):
    data = client.get(url).data["destination_change"]
    return {key: data[key] for key in ("version_id", "expected_state_version")}


def test_member_refreshes_a_stale_replacement_outside_locks(monkeypatch):
    from django.db import connection

    scenario, payout, old, account = replacement()
    depth = len(connection.atomic_blocks)

    def retrieve(account_id):
        assert len(connection.atomic_blocks) == depth
        return ready_snapshot(
            account_id=account_id, eur_bank_account_id=account.external_account_id
        )

    gateway = provider(monkeypatch, retrieve)
    client, url = member(scenario.traveler, payout)
    stale(account)
    body = shown(client, url)
    assert shown(client, url) == body
    gateway.retrieve_account.assert_called_once_with(account.provider_account_id)
    stale(account)
    response = client.post(url + "/confirm-destination", body, format="json")
    assert response.status_code == 200 and response.data["destination_change"]["confirmed"]
    assert gateway.retrieve_account.call_count == 2
    confirmation = payout.instruction_confirmations.get()
    payout.refresh_from_db()
    assert payout.active_instruction_version.stripe_account_id == old.pk
    approve(scenario, payout, confirmation)
    payout.refresh_from_db()
    assert payout.active_instruction_version.stripe_account_id == account.pk


def test_fresh_replacement_is_not_fetched_again(monkeypatch):
    scenario, payout, _, _ = replacement()
    gateway = provider(monkeypatch, ProviderUnavailable("Offline"))
    client, url = member(scenario.traveler, payout)
    body = shown(client, url)
    assert client.post(url + "/confirm-destination", body, format="json").status_code == 200
    assert client.get(url).data["destination_change"]["confirmed"]
    gateway.retrieve_account.assert_not_called()


@pytest.mark.parametrize("failure", ["unavailable", "not_configured", "not_ready"])
def test_failed_refresh_refuses_confirmation_and_changes_nothing(monkeypatch, failure):
    scenario, payout, old, account = replacement()
    errors = {
        "unavailable": ProviderUnavailable("Offline"),
        "not_configured": ProviderNotConfigured("No key"),
    }

    def retrieve(account_id):
        if failure in errors:
            raise errors[failure]
        return ready_snapshot(
            account_id=account_id,
            eur_bank_account_id=account.external_account_id,
            payouts_enabled=False,
        )

    gateway = provider(monkeypatch, retrieve)
    client, url = member(scenario.traveler, payout)
    body = shown(client, url)
    checked = stale(account)
    assert client.post(url + "/confirm-destination", body, format="json").status_code == 409
    response = client.get(url)
    assert response.status_code == 200 and "destination_change" not in response.data
    account.refresh_from_db()
    if failure in errors:
        # The outage leaves the readiness stale, so the read tried again.
        assert gateway.retrieve_account.call_count == 2
        assert account.readiness_checked_at == checked
    else:
        gateway.retrieve_account.assert_called_once()
        assert account.status != "ready"
    before = (payout.state_version, payout.status, payout.block_reason)
    payout.refresh_from_db()
    assert before == (payout.state_version, payout.status, payout.block_reason)
    assert payout.active_instruction_version.stripe_account_id == old.pk
    assert not payout.instruction_confirmations.exists()


@pytest.mark.parametrize("change", ["replaced", "retired", "other_account", "hold", "amount"])
def test_member_confirmation_revalidates_after_readiness_refresh(monkeypatch, change):
    from apps.finance.payout_domain import open_hold, revise_amount_locked

    scenario, payout, old, account = replacement()
    client, url = member(scenario.traveler, payout)
    body = shown(client, url)
    stale(account)

    def retrieve(account_id):
        if change == "replaced":
            replace_account(scenario, payout, account, "acct_thirdDestination5555")
        elif change == "retired":
            retire_account(actor=scenario.admin, account_id=account.pk, reason="Wrong country")
        elif change == "hold":
            open_hold(actor=scenario.admin, payout_id=payout.pk, kind="manual",
                      reason_code="check", source_reference="refresh")
        elif change == "amount":
            locked = Payout.objects.get(pk=payout.pk)
            revise_amount_locked(locked, amount=locked.amount_eur_cents - 1,
                                 settlement_reference="refresh", reason_code="settlement")
        return ready_snapshot(
            account_id="acct_other" if change == "other_account" else account_id,
            eur_bank_account_id=account.external_account_id,
        )

    gateway = provider(monkeypatch, retrieve)
    assert client.post(url + "/confirm-destination", body, format="json").status_code == 409
    gateway.retrieve_account.assert_called_once_with(account.provider_account_id)
    payout.refresh_from_db()
    assert payout.active_instruction_version.stripe_account_id == old.pk
    assert not payout.instruction_confirmations.exists()
    assert not payout.instruction_amendments.exists()


def test_only_the_payout_traveler_can_refresh_or_confirm(monkeypatch):
    scenario, payout, _, account = replacement()
    gateway = provider(monkeypatch, ProviderUnavailable("Offline"))
    body = shown(*member(scenario.traveler, payout))
    checked = stale(account)
    for user in (scenario.outsider, scenario.sender):
        client, url = member(user, payout)
        assert client.get(url).status_code == 404
        response = client.post(url + "/confirm-destination", body, format="json")
        assert response.status_code in (403, 404)
    with pytest.raises(PermissionDenied):
        confirm_change(
            actor=scenario.outsider,
            payout=payout,
            new_version_id=payout.active_instruction_version.method.current_version_id,
            expected_state_version=payout.state_version,
        )
    gateway.retrieve_account.assert_not_called()
    account.refresh_from_db()
    assert account.readiness_checked_at == checked
    assert not payout.instruction_confirmations.exists()


def test_consent_binds_both_destinations_and_amount():
    scenario, payout, old, account = replacement()
    confirmation = confirm(scenario, payout)
    for destination in (old, account):
        original = destination.external_account_id
        StripePayoutAccount.objects.filter(pk=destination.pk).update(external_account_id="ba_changed")
        with pytest.raises(ValidationError):
            approve(scenario, payout, confirmation)
        StripePayoutAccount.objects.filter(pk=destination.pk).update(external_account_id=original)
    payout.amount_eur_cents -= 1
    payout.payout_amount_minor -= 1
    assert review_change(payout) is None
    assert not payout.instruction_amendments.exists()


def prepared():
    authorise_auto_stripe(True)
    scenario, payout, old, _ = build_stripe_payout(captures=[3500, 4000])
    charges = execution._resolve_charges(payout.pk, gateway=FakeConnect())
    plan = execution._reserve_dispatch(payout.pk, charges)
    payout.refresh_from_db()
    account = replace_account(scenario, payout, old)
    return scenario, payout, account, plan


def test_retiring_does_not_dispatch_or_leave_a_reserved_cent():
    from apps.finance.models import PayoutFundingRelease

    scenario, payout, account, plan = prepared()
    allocations = list(payout.funding_allocations.order_by("pk"))
    assert len(allocations) == 2
    confirmation = confirm(scenario, payout)
    stale = Payout.objects.get(pk=payout.pk)
    approve(scenario, payout, confirmation)
    execution._block(stale, reason="account_missing")
    with pytest.raises(execution.PayoutBlocked):
        execution._commit_dispatch(plan)
    payout.refresh_from_db()
    assert payout.status == "eligible" and not payout.block_reason
    assert payout.active_instruction_version.stripe_account_id == account.pk
    assert payout.attempts.get().status == "cancelled"
    assert PayoutFundingRelease.objects.filter(allocation__in=allocations).count() == 2
    with pytest.raises(ValidationError):
        approve(scenario, payout, confirmation)
    assert not payout.funding_allocations.filter(release__isnull=True).exists()
    assert payout.funding_allocations.count() == 2


@pytest.mark.parametrize("uncertain", ["transfer", "attempt", "shortfall"])
def test_exposure_or_missing_funding_preserves_all_reservations(uncertain):
    scenario, payout, _, _ = prepared()
    confirmation = confirm(scenario, payout)
    attempt = payout.attempts.get()
    if uncertain == "transfer":
        attempt.operations.update(status="unknown")
    elif uncertain == "attempt":
        payout.attempts.update(status="dispatch_committed")
    else:
        from unittest.mock import patch

        with (
            patch.object(execution, "source_available_cents", return_value=0),
            pytest.raises(ValidationError),
        ):
            approve(scenario, payout, confirmation)
    if uncertain != "shortfall":
        with pytest.raises(ValidationError):
            approve(scenario, payout, confirmation)
    assert payout.funding_allocations.filter(release__isnull=True).count() == 2
    assert not payout.instruction_amendments.exists()


def test_approval_preserves_delivery_protection():
    authorise_auto_stripe(True)
    scenario, payout, old, _ = build_stripe_payout(protection_expired=False)
    Payout.objects.filter(pk=payout.pk).update(status="not_eligible", eligible_at=None)
    new = replace_account(scenario, payout, old)
    approve(scenario, payout, confirm(scenario, payout))
    payout.refresh_from_db()
    assert payout.status == "not_eligible" and payout.eligible_at is None
    assert payout.active_instruction_version.stripe_account_id == new.pk
    assert not payout.attempts.exists()


def test_cancellation_award_keeps_its_original_amount_without_delivery():
    from datetime import timedelta
    from apps.admin_panel.permissions import assign_admin_roles
    from apps.deals.cancellation import cancel_funded_deal
    from apps.deals.models import Deal
    from .test_money_m2_m3_awards_setup import stripe_world

    authorise_auto_stripe(True)
    scenario, _, account, payout, _ = stripe_world("move-award")
    assign_admin_roles(scenario.admin, ["finance"])
    Deal.objects.filter(pk=payout.deal_id).update(
        agreed_pickup_at=timezone.now() + timedelta(hours=2)
    )
    quote = cancel_funded_deal(deal_id=payout.deal_id, actor_id=scenario.sender.pk)
    new = replace_account(scenario, payout, account)
    approve(scenario, payout, confirm(scenario, payout))
    payout.refresh_from_db()
    assert payout.active_instruction_version.stripe_account_id == new.pk
    assert payout.amount_eur_cents == quote.traveler_compensation_eur_cents > 0
    assert payout.status == "eligible" and not payout.attempts.exists()


def test_only_the_active_account_counts_for_retirement():
    from apps.finance import payout_accounts

    scenario, payout, old, account = replacement()
    approve(scenario, payout, confirm(scenario, payout))
    Payout.objects.filter(pk=payout.pk).update(status="processing")
    assert not payout_accounts._affected_payouts(old.pk).exists()
    with pytest.raises(ValidationError) as refused:
        retire_account(
            actor=scenario.admin, account_id=account.pk, reason="Still in use"
        )
    assert refused.value.code == "payout_in_progress"


@pytest.fixture
def race(monkeypatch):
    from .test_phase8fh3_concurrency import _seed_admin_roles, _seed_settings

    monkeypatch.setattr(
        "apps.core.redis_bus.publish_after_commit", lambda *a, **kw: None
    )
    _seed_settings()
    _seed_admin_roles()


@pytest.mark.django_db(transaction=True)
def test_retiring_during_funding_rechecks_the_payout_set(race):
    from concurrent.futures import ThreadPoolExecutor
    from django.db import transaction
    from unittest.mock import patch
    from apps.finance import payout_accounts
    from .test_f1_setup_freeze import in_own_connection, wait_for_a_lock_wait

    # Fund in a second connection while retirement has read the empty set
    # but has not yet acquired the account's method.
    from . import payout_execution_harness as harness

    reconcile = harness.reconcile_attempt

    def fund(**kwargs):
        account = StripePayoutAccount.objects.get(active=True)
        from .factories import make_user
        from apps.admin_panel.permissions import assign_admin_roles

        staff = make_user("retirement-race@example.test", is_staff=True)
        assign_admin_roles(staff, ["finance"])

        def retire():
            return retire_account(
                actor=staff, account_id=account.pk, reason="Review country"
            )

        with (
            ThreadPoolExecutor(max_workers=2) as pool,
            patch.object(
                payout_accounts,
                "_lock_method_for",
                wraps=payout_accounts._lock_method_for,
            ) as lock_method,
        ):
            with transaction.atomic():
                result = reconcile(**kwargs)
                future = pool.submit(in_own_connection(retire))
                # Use a fresh statistics snapshot outside the funding transaction.
                pool.submit(in_own_connection(wait_for_a_lock_wait)).result(timeout=35)
            future.result(timeout=30)
        assert lock_method.call_count >= 2
        return result

    with patch.object(harness, "reconcile_attempt", side_effect=fund):
        _, payout, old, _ = build_stripe_payout()
    old.refresh_from_db()
    assert (
        not old.active and payout.active_instruction_version.stripe_account_id == old.pk
    )


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("other", ["dispatch", "refund"])
def test_approval_serializes_with_money_work(race, other):
    from concurrent.futures import ThreadPoolExecutor
    from threading import Event
    from unittest.mock import patch
    from .test_f1_setup_freeze import in_own_connection, pausing, wait_for_a_lock_wait
    from apps.finance.services import request_refund, RefundAppliedToDeal

    scenario, payout, _, plan = prepared()
    consent = confirm(scenario, payout)
    source = payout.funding_allocations.first().source_attempt
    entered, release = Event(), Event()

    def compete():
        if other == "dispatch":
            with pytest.raises(execution.PayoutBlocked):
                execution._commit_dispatch(plan)
        else:
            with pytest.raises(RefundAppliedToDeal):
                request_refund(
                    order_id=source.order_id,
                    attempt_id=source.pk,
                    amount_eur_cents=1,
                    reason="admin",
                    requested_by_id=scenario.admin.pk,
                    standalone=True,
                    idempotency_key=uuid4(),
                )

    with (
        patch.object(
            execution,
            "release_allocation",
            pausing(execution.release_allocation, entered, release, after=True),
        ),
        ThreadPoolExecutor(max_workers=2) as pool,
    ):
        moving = pool.submit(
            in_own_connection(lambda: approve(scenario, payout, consent))
        )
        try:
            assert entered.wait(20)
            second = pool.submit(in_own_connection(compete))
            wait_for_a_lock_wait()
        finally:
            release.set()
        moving.result(timeout=30)
        second.result(timeout=30)
    assert not source.refunds.exists()
    assert payout.attempts.get().status == "cancelled"
    assert payout.instruction_amendments.count() == 1
