"""Staff review of private product proofs before approving a paid parcel.

No request is approved until every live-required proof is attached and each
attached proof has been opened by the same staff member; checkout refuses a
newly required missing proof so the sender can cancel and repost.
"""

from __future__ import annotations

import json
from copy import deepcopy
from unittest.mock import patch
from uuid import uuid4

import pytest
from django.contrib.messages import get_messages
from django.core.exceptions import PermissionDenied
from django.test import override_settings
from django.urls import reverse

from apps.accounts.models import User
from apps.admin_helper import actions
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.test_parcel_review import (
    TEST_STORAGES,
    make_staff,
    pending_request,
    signed_in,
)
from apps.core.business_settings import get_active_business_settings
from apps.core.models import BusinessSettingsVersion
from apps.finance.models import PaymentAttempt, PaymentOrder, PaymentRefund
from apps.finance.services import OrderNotCollectable, start_checkout
from apps.finance.tests.factories import (
    build_scenario,
    pay_posting_in_full,
    posting_order_for,
)
from apps.finance.views import _finance_error_response
from apps.parcels.approval import decide_approval
from apps.parcels.models import (
    DeliveryRequest,
    ParcelCategory,
    ParcelProof,
    ParcelRequest,
)

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("simulated_stripe")]


class _Store:
    def __init__(self, body: bytes = b"private-proof-bytes", on_get=None):
        self.body = body
        self.on_get = on_get
        self.calls = 0

    def get(self, object_key):
        self.calls += 1
        if self.on_get is not None:
            self.on_get()
        return self.body


def _require_proof(key: str = "medicine") -> None:
    ParcelCategory.objects.filter(key=key).update(
        proof_mode=ParcelCategory.ProofMode.REQUIRED,
        proof_prompt_en="Show the prescription",
        proof_prompt_fr="Montrez l'ordonnance",
        proof_prompt_ar="أظهر الوصفة",
    )


def _line(key: str = "medicine") -> dict:
    return {
        "category": key,
        "category_labels": {"en": "Medicine", "fr": "Médicaments", "ar": "أدوية"},
        "subcategory": None,
        "subcategory_labels": None,
        "quantity": 1,
        "total_weight_kg": "1.00",
        "total_value_eur_cents": 2_000,
    }


def _set_products(request_id: int, count: int = 1) -> None:
    DeliveryRequest.objects.filter(pk=request_id).update(
        products=[_line() for _ in range(count)]
    )


def _attach_proof(request, *, line_index: int = 0) -> ParcelProof:
    return ParcelProof.objects.create(
        owner_id=request.sender_id,
        parcel_id=request.pk,
        line_index=line_index,
        prompt={"en": "Show the prescription"},
        bucket="shiptrip-parcel-test",
        object_key=f"parcel-proofs/{uuid4().hex}.jpg",
        mime_type="image/jpeg",
    )


def _messages(response) -> str:
    return " ".join(str(message) for message in get_messages(response.wsgi_request))


def _enable_stripe() -> None:
    settings_version = get_active_business_settings()
    policy = deepcopy(settings_version.policy)
    policy["payments"]["providers"]["stripe_enabled"] = True
    BusinessSettingsVersion.objects.filter(pk=settings_version.pk).update(
        policy=policy
    )


@override_settings(STORAGES=TEST_STORAGES)
def test_proof_view_returns_private_headers_and_audit_has_no_payload():
    scenario, _order = pending_request("ppr-view")
    pk = scenario.delivery_request.pk
    _set_products(pk)
    _require_proof()
    proof = _attach_proof(scenario.delivery_request)
    ops = make_staff("ppr-view-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    url = reverse("admin_console:request-proof", args=(pk, 0))

    assert client.get(url).status_code == 405

    cases = (
        ("image/jpeg", "inline", "proof.jpg"),
        ("image/png", "inline", "proof.png"),
        ("application/pdf", "attachment", "proof.pdf"),
    )
    for mime, disposition, filename in cases:
        ParcelProof.objects.filter(pk=proof.pk).update(mime_type=mime)
        store = _Store()
        with patch("apps.core.storage.store_for_bucket", return_value=store):
            response = client.post(url)
        assert response.status_code == 200
        assert response.content == b"private-proof-bytes"
        assert response["Content-Type"] == mime
        assert response["Cache-Control"] == "private, no-store"
        assert response["Content-Security-Policy"] == "sandbox"
        assert response["X-Content-Type-Options"] == "nosniff"
        assert response["Content-Disposition"] == (
            f'{disposition}; filename="{filename}"'
        )
        assert response["Referrer-Policy"] == "no-referrer"

    logs = AdminAuditLog.objects.filter(action="request.proof_viewed")
    assert logs.count() == 3
    log = logs.order_by("pk").first()
    assert log.actor_id == ops.pk
    assert log.target_type == "parcels.parcelproof"
    assert log.target_id == str(proof.pk)
    assert (log.before, log.after, log.metadata) == ({}, {}, {})
    assert (log.reason, log.reference) == ("", "")
    text = json.dumps([log.before, log.after, log.metadata, log.reason, log.reference])
    assert proof.object_key not in text
    assert "private-proof-bytes" not in text


@override_settings(STORAGES=TEST_STORAGES)
def test_proof_view_denied_generically_for_wrong_state_own_and_wrong_role():
    scenario, order = pending_request("ppr-deny")
    pk = scenario.delivery_request.pk
    _set_products(pk)
    _require_proof()
    proof = _attach_proof(scenario.delivery_request)
    ops = make_staff("ppr-deny-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    url = reverse("admin_console:request-proof", args=(pk, 0))
    store = _Store()
    with patch("apps.core.storage.store_for_bucket", return_value=store):
        assert (
            client.post(
                reverse("admin_console:request-proof", args=(pk, 7))
            ).status_code
            == 404
        )

        ParcelProof.objects.filter(pk=proof.pk).update(mime_type="text/html")
        assert client.post(url).status_code == 404
        ParcelProof.objects.filter(pk=proof.pk).update(mime_type="image/jpeg")

        ParcelRequest.objects.filter(pk=pk).update(status=ParcelRequest.Status.OPEN)
        assert client.post(url).status_code == 404
        ParcelRequest.objects.filter(pk=pk).update(
            status=ParcelRequest.Status.PENDING_APPROVAL
        )

        PaymentOrder.objects.filter(pk=order.pk).update(
            status=PaymentOrder.Status.REFUND_PENDING
        )
        assert client.post(url).status_code == 404
        PaymentOrder.objects.filter(pk=order.pk).update(status=PaymentOrder.Status.PAID)
    assert store.calls == 0
    assert not AdminAuditLog.objects.filter(action="request.proof_viewed").exists()

    support = make_staff("ppr-deny-support@example.test", AdminRole.SUPPORT)
    with patch("apps.core.storage.store_for_bucket", return_value=store):
        assert signed_in(support).post(url).status_code == 403

    sender = scenario.sender
    assign_admin_roles(sender, (AdminRole.OPS,))
    with patch("apps.core.storage.store_for_bucket", return_value=store):
        assert signed_in(sender).post(url).status_code == 404
    assert store.calls == 0
    assert not AdminAuditLog.objects.filter(action="request.proof_viewed").exists()


@override_settings(STORAGES=TEST_STORAGES)
def test_proof_view_rechecks_role_and_own_case_after_reading_storage():
    scenario, _order = pending_request("ppr-recheck")
    pk = scenario.delivery_request.pk
    _set_products(pk)
    _require_proof()
    _attach_proof(scenario.delivery_request)
    ops = make_staff("ppr-recheck-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    url = reverse("admin_console:request-proof", args=(pk, 0))

    def revoke_role():
        assign_admin_roles(ops, ())

    store = _Store(on_get=revoke_role)
    with patch("apps.core.storage.store_for_bucket", return_value=store):
        response = client.post(url)
    assert response.status_code == 404
    assert b"private-proof-bytes" not in response.content
    assert store.calls == 1
    assert not AdminAuditLog.objects.filter(action="request.proof_viewed").exists()
    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.PENDING_APPROVAL

    other = make_staff("ppr-recheck-own@example.test", AdminRole.OPS)

    def become_owner():
        ParcelRequest.objects.filter(pk=pk).update(sender_id=other.pk)

    store = _Store(on_get=become_owner)
    with patch("apps.core.storage.store_for_bucket", return_value=store):
        response = signed_in(other).post(url)
    assert response.status_code == 404
    assert b"private-proof-bytes" not in response.content
    assert store.calls == 1
    assert not AdminAuditLog.objects.filter(action="request.proof_viewed").exists()


@override_settings(STORAGES=TEST_STORAGES)
def test_proof_view_refuses_bad_stored_bytes_and_out_of_range_line():
    scenario, _order = pending_request("ppr-bad-bytes")
    pk = scenario.delivery_request.pk
    _set_products(pk)
    _require_proof()
    _attach_proof(scenario.delivery_request)
    ops = make_staff("ppr-bad-bytes-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    url = reverse("admin_console:request-proof", args=(pk, 0))

    for body in (b"", b"x" * (10 * 1024 * 1024 + 1)):
        store = _Store(body=body)
        with patch("apps.core.storage.store_for_bucket", return_value=store):
            assert client.post(url).status_code == 404
        assert store.calls == 1

    out_of_range = reverse("admin_console:request-proof", args=(pk, 20))
    store = _Store()
    with patch("apps.core.storage.store_for_bucket", return_value=store):
        assert client.post(out_of_range).status_code == 404
    assert store.calls == 0
    assert not AdminAuditLog.objects.filter(action="request.proof_viewed").exists()


@override_settings(STORAGES=TEST_STORAGES)
def test_approval_refused_until_same_staff_member_opens_every_proof():
    scenario, _order = pending_request("ppr-approve")
    pk = scenario.delivery_request.pk
    _set_products(pk, count=2)
    _require_proof()
    proof_a = _attach_proof(scenario.delivery_request, line_index=0)
    proof_b = _attach_proof(scenario.delivery_request, line_index=1)
    ops = make_staff("ppr-approve-ops@example.test", AdminRole.OPS)
    other = make_staff("ppr-approve-other@example.test", AdminRole.OPS)
    client = signed_in(ops)
    detail_url = reverse("admin_console:request-detail", args=(pk,))
    decision_url = reverse("admin_console:request-approval", args=(pk,))

    detail = client.get(detail_url).content.decode()
    assert "Open every product proof before approving" in detail
    assert "reject the request to start a full refund" in detail
    assert reverse("admin_console:request-proof", args=(pk, 0)) in detail
    assert reverse("admin_console:request-proof", args=(pk, 1)) in detail

    def approve():
        return client.post(
            decision_url,
            {"decision": "approve", "reason": "Declaration checked."},
        )

    store = _Store()
    with patch("apps.core.storage.store_for_bucket", return_value=store):
        refused = approve()
        assert refused.status_code == 200
        assert "Declaration checked." in refused.content.decode()
        assert "Open every product proof before approving this request." in _messages(refused)
        assert "approval_proof_not_reviewed" not in _messages(refused)

        other_client = signed_in(other)
        for index in (0, 1):
            assert (
                other_client.post(
                    reverse("admin_console:request-proof", args=(pk, index))
                ).status_code
                == 200
            )

        refused = approve()
        assert "Open every product proof before approving this request." in _messages(refused)
        assert "approval_proof_not_reviewed" not in _messages(refused)

        assert (
            client.post(
                reverse("admin_console:request-proof", args=(pk, 0))
            ).status_code
            == 200
        )
        refused = approve()
        assert "Open every product proof before approving this request." in _messages(refused)
        assert "approval_proof_not_reviewed" not in _messages(refused)
        scenario.delivery_request.refresh_from_db()
        assert scenario.delivery_request.status == ParcelRequest.Status.PENDING_APPROVAL
        assert not AdminAuditLog.objects.filter(
            action="request.approval_approved"
        ).exists()

        assert (
            client.post(
                reverse("admin_console:request-proof", args=(pk, 1))
            ).status_code
            == 200
        )
        accepted = approve()
        assert accepted.status_code == 302
        assert "approved and published" in _messages(accepted)

    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.OPEN
    approved = AdminAuditLog.objects.get(action="request.approval_approved")
    assert approved.actor_id == ops.pk
    viewed = set(
        AdminAuditLog.objects.filter(
            action="request.proof_viewed", actor=ops
        ).values_list("target_id", flat=True)
    )
    assert viewed == {str(proof_a.pk), str(proof_b.pk)}


@override_settings(STORAGES=TEST_STORAGES)
def test_approval_refused_when_live_required_proof_missing_and_rejection_refunds():
    scenario, _order = pending_request("ppr-missing")
    pk = scenario.delivery_request.pk
    _set_products(pk)
    _require_proof()
    ops = make_staff("ppr-missing-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    decision_url = reverse("admin_console:request-approval", args=(pk,))

    refused = client.post(decision_url, {"decision": "approve", "reason": "Checked."})
    assert refused.status_code == 200
    assert "Checked." in refused.content.decode()
    assert "A required product proof is missing." in _messages(refused)
    assert "approval_proof_missing" not in _messages(refused)
    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.PENDING_APPROVAL
    assert not AdminAuditLog.objects.filter(
        action="request.approval_approved"
    ).exists()

    rejected = client.post(decision_url, {"decision": "reject", "reason": "No proof."})
    assert rejected.status_code == 302
    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.REJECTED
    assert PaymentRefund.objects.filter(
        reason=PaymentRefund.Reason.APPROVAL_REJECTED
    ).exists()
    assert AdminAuditLog.objects.filter(
        action="request.approval_rejected", actor=ops
    ).exists()


@override_settings(STORAGES=TEST_STORAGES)
def test_rejection_still_possible_with_an_unreviewed_proof():
    scenario, _order = pending_request("ppr-reject-proof")
    pk = scenario.delivery_request.pk
    _set_products(pk)
    _require_proof()
    _attach_proof(scenario.delivery_request)
    ops = make_staff("ppr-reject-proof-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    response = client.post(
        reverse("admin_console:request-approval", args=(pk,)),
        {"decision": "reject", "reason": "Proof not acceptable."},
    )
    assert response.status_code == 302
    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.REJECTED


@override_settings(STORAGES=TEST_STORAGES)
def test_checkout_refuses_newly_required_missing_proof_with_repost_message():
    _enable_stripe()
    scenario = build_scenario(prefix="ppr-checkout", open_request=False)
    pk = scenario.delivery_request.pk
    _set_products(pk, count=2)
    _require_proof()
    order = posting_order_for(scenario.delivery_request)

    with pytest.raises(OrderNotCollectable) as caught:
        start_checkout(
            order_id=order.pk, provider="stripe", actor_id=scenario.sender.pk
        )
    assert caught.value.code == "order_not_collectable"
    refusal = _finance_error_response(caught.value)
    assert refusal.status_code == 409
    assert refusal.data["code"] == "order_not_collectable"
    assert refusal.data["reason"] == "proof_required"
    ordinary = _finance_error_response(
        OrderNotCollectable("Closed.", order_status="cancelled")
    )
    assert ordinary.data["code"] == "order_not_collectable"
    assert ordinary.data["order_status"] == "cancelled"
    assert "reason" not in ordinary.data
    message = str(caught.value).lower()
    assert "cancel this request" in message
    assert "post it again" in message
    assert "proof" in message
    assert not PaymentAttempt.objects.filter(order=order).exists()

    _attach_proof(scenario.delivery_request, line_index=0)
    with pytest.raises(OrderNotCollectable):
        start_checkout(
            order_id=order.pk, provider="stripe", actor_id=scenario.sender.pk
        )
    assert not PaymentAttempt.objects.filter(order=order).exists()

    _attach_proof(scenario.delivery_request, line_index=1)
    session = start_checkout(
        order_id=order.pk, provider="stripe", actor_id=scenario.sender.pk
    )
    assert session.attempt.order_id == order.pk
    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.requires_approval is True


@override_settings(STORAGES=TEST_STORAGES)
def test_delayed_webhook_never_publishes_without_mandatory_staff_review():
    scenario = build_scenario(prefix="ppr-webhook", open_request=False)
    pk = scenario.delivery_request.pk
    _set_products(pk)
    _require_proof()
    assert scenario.delivery_request.requires_approval is False

    pay_posting_in_full(scenario.delivery_request)

    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.requires_approval is True
    assert scenario.delivery_request.status == ParcelRequest.Status.PENDING_APPROVAL


def test_helper_cannot_post_approval_or_proof_routes():
    for code in ("request-approval", "request-proof"):
        assert code in actions.NEVER
        assert actions.NEVER[code].endswith(".")
        assert code not in actions.CONSOLE_POSTS
        assert code not in actions.registry()


@override_settings(STORAGES=TEST_STORAGES)
def test_proof_storage_outage_returns_503_and_logs_without_private_data():
    from botocore.exceptions import ClientError

    scenario, _order = pending_request("ppr-outage")
    pk = scenario.delivery_request.pk
    _set_products(pk)
    _require_proof()
    proof = _attach_proof(scenario.delivery_request)
    ops = make_staff("ppr-outage-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    url = reverse("admin_console:request-proof", args=(pk, 0))

    store = _Store(
        on_get=lambda: (_ for _ in ()).throw(
            RuntimeError(f"endpoint down for {proof.bucket}/{proof.object_key}")
        )
    )
    with (
        patch("apps.core.storage.store_for_bucket", return_value=store),
        patch("apps.admin_panel.console_requests.logger.error") as logged,
    ):
        response = client.post(url)
    assert response.status_code == 503
    assert "temporarily unavailable" in response.content.decode().lower()
    text = " ".join(str(arg) for arg in logged.call_args.args)
    assert proof.object_key not in text
    assert proof.bucket not in text
    assert not AdminAuditLog.objects.filter(action="request.proof_viewed").exists()

    missing = ClientError(
        {"Error": {"Code": "NoSuchKey"}, "ResponseMetadata": {"HTTPStatusCode": 404}},
        "GetObject",
    )
    store = _Store(on_get=lambda: (_ for _ in ()).throw(missing))
    with patch("apps.core.storage.store_for_bucket", return_value=store):
        assert client.post(url).status_code == 404


@override_settings(STORAGES=TEST_STORAGES)
def test_role_revoked_before_decision_is_refused_with_fresh_authority():
    scenario, _order = pending_request("ppr-revoked")
    pk = scenario.delivery_request.pk
    ops = make_staff("ppr-revoked-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    stale_ops = User.objects.get(pk=ops.pk)
    assign_admin_roles(ops, (AdminRole.SUPPORT,))

    with pytest.raises(PermissionDenied):
        decide_approval(
            actor=stale_ops, request_id=pk, approve=False, reason="Revoked."
        )
    response = client.post(
        reverse("admin_console:request-approval", args=(pk,)),
        {"decision": "reject", "reason": "Revoked."},
    )
    assert response.status_code == 403
    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.PENDING_APPROVAL
    assert not AdminAuditLog.objects.filter(
        action__startswith="request.approval_"
    ).exists()
