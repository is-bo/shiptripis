from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from threading import Barrier
from unittest.mock import patch
from uuid import uuid4

import pytest
from django.contrib.auth import get_user_model
from django.core.exceptions import PermissionDenied
from django.db import connections
from django.utils import timezone

from apps.accounts.deletion import blockers_for
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole, assign_admin_roles, has_admin_permission
from apps.admin_panel.tests.test_parcel_review import make_staff, pending_request
from apps.core import channels
from apps.core.case_retention import request_due
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.core.tests.test_l10_staff_and_accounts import seed_admin_roles
from apps.finance.jobs import EXPIRED_REQUEST_CHOICE_WINDOW, JobDeferred, handle_deposit_expiry_refund
from apps.finance.models import PaymentAttempt, PaymentRefund, ScheduledJob
from apps.finance.money import convert_eur_cents
from apps.finance.services import RefundNotPermitted, request_refund
from apps.finance.tests.factories import (
    build_scenario,
    enable_test_chargily,
    pay_posting_in_full,
    reconcile_test_capture,
    simulated_stripe_rail,
)
from apps.matching.find_travelers import request_ineligibility
from apps.matching.v1_services import RequestNotOpen
from apps.parcels.approval import decide_approval
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.parcels.moderation import RequestModerationError
from apps.parcels.services import (
    ParcelNotCancellable,
    cancel_delivery_request,
    update_delivery_request,
)

S = ParcelRequest.Status
TERMINAL = {
    "approve": {S.OPEN, S.REJECTED},
    "cancel": {S.REJECTED, S.CANCELLED},
    "expiry": {S.REJECTED, S.EXPIRED},
}


def _alert_jobs():
    return ScheduledJob.objects.filter(kind=ScheduledJob.Kind.DISCOVERY_ROUTE_ALERTS)


def _created_calls(publish):
    return [c for c in publish.call_args_list if c.args and c.args[0] == channels.PARCEL_CREATED]


def _assert_quiet(publish):
    assert not _alert_jobs().exists() and not _created_calls(publish)
    assert not PaymentRefund.objects.exists()


def _error_code(job, error):
    try:
        job()
    except error as exc:
        return exc.code
    return None


@pytest.mark.django_db
def test_expiry_grace_and_decision_publish_only_after_approval():
    seed_business_settings()
    seed_admin_roles()
    with simulated_stripe_rail(), patch("apps.core.redis_bus.publish_after_commit") as publish:
        scenario, order = pending_request("ap-grace")
        request = scenario.delivery_request
        pk = request.pk
        ops = make_staff("ap-grace-ops@example.test", AdminRole.OPS)
        attempt = order.attempts.get(status=PaymentAttempt.Status.SUCCEEDED)
        _assert_quiet(publish)
        # A repeated payment callback cannot publish a request awaiting approval.
        reconcile_test_capture(attempt)
        _assert_quiet(publish)
        with pytest.raises(RequestNotOpen):
            scenario.propose()
        # Deadline passed inside the 7-day grace window: expiry defers, still pending.
        DeliveryRequest.objects.filter(pk=pk).update(deadline_at=timezone.now() - timedelta(hours=1))
        with pytest.raises(JobDeferred) as deferred:
            handle_deposit_expiry_refund({"delivery_request_id": pk})
        assert deferred.value.code == "sender_choice_open"
        request.refresh_from_db()
        assert request.status == S.PENDING_APPROVAL
        _assert_quiet(publish)
        with pytest.raises(RequestModerationError) as refused:
            decide_approval(actor=ops, request_id=pk, approve=True, reason="Late.")
        assert refused.value.code == "approval_deadline_passed"
        # The sender's grace extension re-arms the deadline and still only stays pending.
        update_delivery_request(
            request_id=pk,
            actor_id=scenario.sender.pk,
            changes={"deadline_at": timezone.now() + timedelta(days=2)},
        )
        request.refresh_from_db()
        assert request.status == S.PENDING_APPROVAL
        _assert_quiet(publish)
        decide_approval(actor=ops, request_id=pk, approve=True, reason="Checked.")
        request.refresh_from_db()
        assert request.status == S.OPEN
        assert list(_alert_jobs().values_list("key", flat=True)) == [f"discovery_route_alerts:request:{pk}"]
        assert len(_created_calls(publish)) == 1
        # Repeated callbacks and decisions publish nothing more.
        reconcile_test_capture(attempt)
        for approve in (True, False):
            with pytest.raises(RequestModerationError) as repeat:
                decide_approval(actor=ops, request_id=pk, approve=approve, reason="Again.")
            assert repeat.value.code == "approval_not_pending"
        assert list(_alert_jobs().values_list("key", flat=True)) == [f"discovery_route_alerts:request:{pk}"]
        assert len(_created_calls(publish)) == 1
        assert not PaymentRefund.objects.exists()
        assert AdminAuditLog.objects.filter(action="request.approval_approved").count() == 1


@pytest.mark.django_db
def test_standalone_refund_is_blocked_while_awaiting_approval():
    seed_business_settings()
    seed_admin_roles()
    with simulated_stripe_rail():
        _scenario, order = pending_request("ap-standalone")
        ops = make_staff("ap-standalone-ops@example.test", AdminRole.OPS)
        attempt = order.attempts.get(status=PaymentAttempt.Status.SUCCEEDED)
        with pytest.raises(RefundNotPermitted) as refused:
            request_refund(order_id=order.pk, attempt_id=attempt.pk, amount_eur_cents=order.amount_eur_cents,
                reason=PaymentRefund.Reason.ADMIN, requested_by_id=ops.pk, standalone=True, idempotency_key=uuid4())
        assert "awaiting approval" in str(refused.value)
        assert not PaymentRefund.objects.exists()


@pytest.mark.django_db
def test_revoked_role_is_refused_despite_cached_permissions():
    seed_business_settings()
    seed_admin_roles()
    with simulated_stripe_rail():
        scenario, _order = pending_request("ap-stale")
        request = scenario.delivery_request
        ops = make_staff("ap-stale-ops@example.test", AdminRole.OPS)
        assert has_admin_permission(ops, "manage_requests")
        assign_admin_roles(get_user_model().objects.get(pk=ops.pk), ())
        assert has_admin_permission(ops, "manage_requests")  # stale cache would allow
        with pytest.raises(PermissionDenied):
            decide_approval(actor=ops, request_id=request.pk, approve=True, reason="Stale.")
        request.refresh_from_db()
        assert request.status == S.PENDING_APPROVAL
        assert not AdminAuditLog.objects.filter(action__startswith="request.approval_").exists()
        assert not PaymentRefund.objects.exists()


@pytest.mark.django_db
def test_dzd_rejection_refunds_original_provider_minor_amount():
    seed_admin_roles()
    enable_test_chargily()
    with simulated_stripe_rail():
        scenario = build_scenario(prefix="ap-dzd", open_request=False)
        pk = scenario.delivery_request.pk
        ParcelRequest.objects.filter(pk=pk).update(requires_approval=True)
        order = pay_posting_in_full(scenario.delivery_request, provider="chargily")
        scenario.delivery_request.refresh_from_db()
        assert scenario.delivery_request.status == S.PENDING_APPROVAL
        ops = make_staff("ap-dzd-ops@example.test", AdminRole.OPS)
        decide_approval(actor=ops, request_id=pk, approve=False, reason="Not allowed.")
        attempt = order.attempts.get(status=PaymentAttempt.Status.SUCCEEDED)
        refund = PaymentRefund.objects.get(reason=PaymentRefund.Reason.APPROVAL_REJECTED)
        assert attempt.provider == "chargily" and attempt.payment_currency == "DZD"
        assert refund.provider == "chargily"
        assert refund.amount_eur_cents == order.amount_eur_cents
        assert attempt.provider_amount_minor == convert_eur_cents(order.amount_eur_cents, to_currency="DZD", rate_micros=260000000)
        assert refund.provider_amount_minor == attempt.provider_amount_minor
        assert refund.status == PaymentRefund.Status.PENDING


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("opponent", ["approve", "cancel", "expiry"])
def test_reject_races_with_opponent(opponent):
    seed_business_settings()
    seed_admin_roles()
    with simulated_stripe_rail(), patch("apps.core.redis_bus.publish_after_commit") as publish:
        scenario, order = pending_request(f"ap-race-{opponent}")
        request = scenario.delivery_request
        pk, sender_id = request.pk, scenario.sender.pk
        if opponent == "expiry":
            DeliveryRequest.objects.filter(pk=pk).update(
                deadline_at=timezone.now() - EXPIRED_REQUEST_CHOICE_WINDOW - timedelta(hours=1)
            )
        ops = make_staff(f"ap-race-{opponent}-ops@example.test", AdminRole.OPS)
        gate = Barrier(2)

        def run(job):
            try:
                gate.wait(timeout=10)
                return job()
            finally:
                connections.close_all()

        def decide(approve):
            return _error_code(
                lambda: decide_approval(actor=ops, request_id=pk, approve=approve, reason="Checked."),
                RequestModerationError,
            )

        def cancel():
            return _error_code(
                lambda: cancel_delivery_request(request_id=pk, actor_id=sender_id),
                ParcelNotCancellable,
            )

        other = {"approve": lambda: decide(True), "cancel": cancel, "expiry": lambda: handle_deposit_expiry_refund({"delivery_request_id": pk})}[opponent]
        with ThreadPoolExecutor(max_workers=2) as workers:
            reject_result, other_result = list(workers.map(run, (lambda: decide(False), other)))
        request.refresh_from_db()
        assert request.status in TERMINAL[opponent]
        created = _created_calls(publish)
        if request.status == S.OPEN:
            assert opponent == "approve" and other_result is None
            assert reject_result == "approval_not_pending"
            assert not PaymentRefund.objects.exists()
            assert AdminAuditLog.objects.filter(action="request.approval_approved").count() == 1
            assert not AdminAuditLog.objects.filter(action="request.approval_rejected").exists()
            assert list(_alert_jobs().values_list("key", flat=True)) == [f"discovery_route_alerts:request:{pk}"]
            assert len(created) == 1
        else:
            assert not _alert_jobs().exists() and not created
            assert reject_result == (None if request.status == S.REJECTED else "approval_not_pending")
            [refund] = PaymentRefund.objects.all()
            assert refund.amount_eur_cents == order.amount_eur_cents
            assert refund.provider_amount_minor == order.amount_eur_cents
            approved = AdminAuditLog.objects.filter(action="request.approval_approved").exists()
            rejected = AdminAuditLog.objects.filter(action="request.approval_rejected").count()
            if request.status == S.REJECTED:
                if opponent == "approve":
                    assert other_result == "approval_not_pending"
                assert any(
                    call.args
                    and call.args[0] == channels.PARCEL_CANCELLED
                    and call.args[1].get("reason") == "approval_rejected"
                    and call.args[1].get("status") == "rejected"
                    for call in publish.call_args_list
                )
                assert refund.reason == PaymentRefund.Reason.APPROVAL_REJECTED
                assert rejected == 1 and not approved
            else:
                assert opponent != "approve"
                assert not approved and not rejected
                assert refund.reason == (PaymentRefund.Reason.SENDER_CANCELLED if request.status == S.CANCELLED else PaymentRefund.Reason.DEPOSIT_EXPIRY)
        if opponent == "expiry" and request.status == S.EXPIRED:
            assert other_result.startswith("refunds_raised")
        if opponent == "expiry" and request.status != S.EXPIRED:
            assert other_result == "request_rejected"
        # A repeat decision or payment callback cannot duplicate anything.
        with pytest.raises(RequestModerationError) as repeat:
            decide_approval(actor=ops, request_id=pk, approve=False, reason="Again.")
        assert repeat.value.code == "approval_not_pending"
        reconcile_test_capture(order.attempts.get(status=PaymentAttempt.Status.SUCCEEDED))
        request.refresh_from_db()
        assert request.status in TERMINAL[opponent]
        open_now = request.status == S.OPEN
        assert PaymentRefund.objects.count() == (0 if open_now else 1)
        assert len(_created_calls(publish)) == int(open_now)
        assert AdminAuditLog.objects.filter(action__startswith="request.approval_").count() == (
            0 if request.status in (S.CANCELLED, S.EXPIRED) else 1
        )


@pytest.mark.django_db
def test_rejected_request_keeps_request_and_refund_blockers_until_settled(
    django_capture_on_commit_callbacks,
):
    seed_business_settings()
    seed_admin_roles()
    with simulated_stripe_rail():
        scenario, order = pending_request("ap-retention")
        request = scenario.delivery_request
        sender = scenario.sender
        ops = make_staff("ap-retention-ops@example.test", AdminRole.OPS)
        future_cutoff = timezone.now() + timedelta(days=1)

        assert request_ineligibility(request) == "pending_approval"
        assert "open_requests" in blockers_for(sender)
        assert "pending_refunds" not in blockers_for(sender)
        assert not request_due(request, cutoff=future_cutoff, lock=False)

        with django_capture_on_commit_callbacks(execute=False) as staged:
            decide_approval(
                actor=ops, request_id=request.pk, approve=False, reason="Not allowed."
            )
        request.refresh_from_db()
        assert request.status == S.REJECTED
        assert request_ineligibility(request) == "closed"
        assert "open_requests" not in blockers_for(sender)
        assert "pending_refunds" in blockers_for(sender)
        assert PaymentRefund.objects.get(order=order).status == PaymentRefund.Status.PENDING
        assert not request_due(request, cutoff=future_cutoff, lock=False)

        with django_capture_on_commit_callbacks(execute=True):
            for callback in staged:
                callback()
        request.refresh_from_db()
        assert PaymentRefund.objects.get(order=order).status == PaymentRefund.Status.SUCCEEDED
        assert "open_requests" not in blockers_for(sender)
        assert "pending_refunds" not in blockers_for(sender)
        assert not request_due(request, cutoff=future_cutoff, lock=False)
        assert request_due(
            request,
            cutoff=future_cutoff,
            lock=False,
            now=timezone.now() + timedelta(days=1200),
        )
