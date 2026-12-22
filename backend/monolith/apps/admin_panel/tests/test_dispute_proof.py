"""Staff opening the private product proof of a parcel under an open dispute.

Only staff who can handle a dispute (change its state or resolve it), never on
their own case, only while the dispute is open. Every opening is audited, and
opening changes nothing about the proof, the request or any retention date.
"""

from __future__ import annotations

from unittest.mock import patch

import pytest
from django.db import connection
from django.test import Client, override_settings
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone

from apps.accounts.models import User
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.test_parcel_proof_review import _Store, _attach_proof, _line
from apps.admin_panel.tests.test_parcel_review import (
    TEST_STORAGES,
    make_staff,
    signed_in,
)
from apps.deals.models import Deal
from apps.deals.tests.phase4_factories import delivered_scenario
from apps.disputes.models import Dispute
from apps.disputes.services import open_dispute
from apps.parcels.models import DeliveryRequest, ParcelProof

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("simulated_stripe")]

HANDLER_ROLES = (
    AdminRole.OPS,
    AdminRole.TRUST,
    AdminRole.FINANCE,
    AdminRole.SUPER_ADMIN,
)


def disputed(client, prefix: str, *, proofs=(0,)):
    """A delivered parcel of six lines, with a proof on `proofs`, under dispute."""

    scenario = delivered_scenario(client, prefix=prefix)
    parcel = scenario.delivery_request
    DeliveryRequest.objects.filter(pk=parcel.pk).update(
        products=[_line() for _ in range(6)]
    )
    attached = [_attach_proof(parcel, line_index=index) for index in proofs]
    dispute = open_dispute(
        deal_id=scenario.deal.pk,
        actor_id=scenario.sender.pk,
        category=Dispute.Category.DAMAGED,
        reason_text="Private claim.",
    )
    return scenario, dispute, attached


def proof_url(dispute, line_index: int = 0) -> str:
    return reverse("admin_console:dispute-proof", args=(dispute.pk, line_index))


def post(client, url: str, store: _Store):
    with patch("apps.core.storage.store_for_bucket", return_value=store):
        return client.post(url)


def viewed() -> int:
    return AdminAuditLog.objects.filter(action="dispute.proof_viewed").count()


def set_status(dispute, status: str) -> None:
    changes = {"status": status}
    if status == Dispute.Status.RESOLVED:
        changes |= {
            "resolution": Dispute.Resolution.FULL_SENDER_REFUND,
            "resolved_at": timezone.now(),
            "resolved_by_id": dispute.opened_by_id,
        }
    Dispute.objects.filter(pk=dispute.pk).update(**changes)


def make_party_staff(user, role: str) -> None:
    User.objects.filter(pk=user.pk).update(is_staff=True)
    user.refresh_from_db()
    assign_admin_roles(user, (role,))


@override_settings(STORAGES=TEST_STORAGES)
def test_every_handler_role_opens_the_proof_in_every_active_status(client):
    _scenario, dispute, (proof,) = disputed(client, "dp-allow")
    staff = [make_staff(f"dp-allow-{role}@example.test", role) for role in HANDLER_ROLES]
    clients = [signed_in(user) for user in staff]
    expected = []
    for status in Dispute.ACTIVE_STATUSES:
        set_status(dispute, status)
        for user, staff_client in zip(staff, clients):
            before = AdminAuditLog.objects.count()
            store = _Store()
            response = post(staff_client, proof_url(dispute), store)
            assert response.status_code == 200
            assert response.content == b"private-proof-bytes"
            assert AdminAuditLog.objects.count() == before + 1
            expected.append(user.pk)

    logs = list(
        AdminAuditLog.objects.filter(action="dispute.proof_viewed").order_by(
            "created_at", "pk"
        )
    )
    assert sorted(log.actor_id for log in logs) == sorted(expected)
    for log in logs:
        assert log.target_type == "parcels.parcelproof"
        assert log.target_id == str(proof.pk)
        assert log.reason == "Review dispute evidence"
        assert log.metadata == {"dispute_id": dispute.pk, "line_index": 0}
        assert (log.before, log.after, log.reference) == ({}, {}, "")
    assert not AdminAuditLog.objects.filter(action="request.proof_viewed").exists()


@override_settings(STORAGES=TEST_STORAGES)
def test_proof_is_served_with_private_headers(client):
    _scenario, dispute, (proof,) = disputed(client, "dp-headers")
    staff_client = signed_in(make_staff("dp-headers@example.test", AdminRole.OPS))
    for mime, disposition, filename in (
        ("image/jpeg", "inline", "proof.jpg"),
        ("image/png", "inline", "proof.png"),
        ("application/pdf", "attachment", "proof.pdf"),
    ):
        ParcelProof.objects.filter(pk=proof.pk).update(mime_type=mime)
        response = post(staff_client, proof_url(dispute), _Store())
        assert response.status_code == 200
        assert response["Content-Type"] == mime
        assert response["Content-Disposition"] == (
            f'{disposition}; filename="{filename}"'
        )
        assert response["Cache-Control"] == "private, no-store"
        assert response["Content-Security-Policy"] == "sandbox"
        assert response["X-Content-Type-Options"] == "nosniff"
        assert response["Referrer-Policy"] == "no-referrer"


@override_settings(STORAGES=TEST_STORAGES)
def test_view_only_and_own_case_staff_get_404_without_reading_the_file(client):
    scenario, dispute, _proofs = disputed(client, "dp-who")
    support = make_staff("dp-who-support@example.test", AdminRole.SUPPORT)
    make_party_staff(scenario.sender, AdminRole.OPS)
    make_party_staff(scenario.traveler, AdminRole.FINANCE)
    store = _Store()
    for user in (support, scenario.sender, scenario.traveler):
        assert post(signed_in(user), proof_url(dispute), store).status_code == 404
    assert store.calls == 0
    assert viewed() == 0


@override_settings(STORAGES=TEST_STORAGES)
def test_closed_dispute_wrong_line_wrong_owner_or_type_answer_404(client):
    scenario, dispute, (proof,) = disputed(client, "dp-state")
    other = delivered_scenario(client, prefix="dp-state-other")
    _attach_proof(other.delivery_request, line_index=1)
    staff_client = signed_in(make_staff("dp-state@example.test", AdminRole.OPS))
    store = _Store()

    for status in (Dispute.Status.RESOLVED, Dispute.Status.CLOSED):
        set_status(dispute, status)
        assert post(staff_client, proof_url(dispute), store).status_code == 404
    set_status(dispute, Dispute.Status.OPEN)

    # Line 1 has a proof on another parcel only; line 3 has none; 20 is out of range.
    for line_index in (1, 3, 20):
        url = proof_url(dispute, line_index)
        assert post(staff_client, url, store).status_code == 404
    assert (
        post(
            staff_client,
            reverse("admin_console:dispute-proof", args=(dispute.pk + 999, 0)),
            store,
        ).status_code
        == 404
    )

    for changes in ({"mime_type": "text/html"}, {"owner_id": scenario.traveler.pk}):
        original = ParcelProof.objects.values("mime_type", "owner_id").get(pk=proof.pk)
        ParcelProof.objects.filter(pk=proof.pk).update(**changes)
        assert post(staff_client, proof_url(dispute), store).status_code == 404
        ParcelProof.objects.filter(pk=proof.pk).update(**original)

    assert store.calls == 0
    assert viewed() == 0


@override_settings(STORAGES=TEST_STORAGES)
def test_storage_failure_returns_503_and_missing_or_oversized_file_answers_404(client):
    _scenario, dispute, _proofs = disputed(client, "dp-store")
    staff_client = signed_in(make_staff("dp-store@example.test", AdminRole.OPS))

    def fail():
        raise OSError("storage down")

    outage_store = _Store(on_get=fail)
    outage = post(staff_client, proof_url(dispute), outage_store)
    assert outage.status_code == 503
    assert "temporarily unavailable" in outage.content.decode().lower()
    assert outage_store.calls == 1

    for store in (
        _Store(on_get=lambda: (_ for _ in ()).throw(FileNotFoundError())),
        _Store(body=b""),
        _Store(body=b"x" * (10 * 1024 * 1024 + 1)),
    ):
        assert post(staff_client, proof_url(dispute), store).status_code == 404
        assert store.calls == 1
    assert viewed() == 0


@override_settings(STORAGES=TEST_STORAGES)
def test_rule_changed_while_reading_answers_404_without_audit(client):
    scenario, dispute, (proof,) = disputed(client, "dp-recheck")

    def resolved(user):
        set_status(dispute, Dispute.Status.RESOLVED)

    def closed(user):
        set_status(dispute, Dispute.Status.CLOSED)

    def downgraded(user):
        assign_admin_roles(user, (AdminRole.SUPPORT,))

    def unassigned(user):
        assign_admin_roles(user, ())

    def deactivated(user):
        User.objects.filter(pk=user.pk).update(is_active=False)

    def became_sender(user):
        DeliveryRequest.objects.filter(pk=scenario.delivery_request.pk).update(
            sender_id=user.pk
        )

    def became_traveler(user):
        Deal.objects.filter(pk=scenario.deal.pk).update(traveler_id=user.pk)

    def replaced(user):
        ParcelProof.objects.filter(pk=proof.pk).update(object_key="parcel-proofs/new")

    changes = (
        resolved,
        closed,
        downgraded,
        unassigned,
        deactivated,
        became_sender,
        became_traveler,
        replaced,
    )
    for index, change in enumerate(changes):
        user = make_staff(f"dp-recheck-{index}@example.test", AdminRole.OPS)
        staff_client = signed_in(user)
        sender_id = scenario.delivery_request.sender_id
        traveler_id = scenario.deal.traveler_id
        store = _Store(on_get=lambda: change(user))
        response = post(staff_client, proof_url(dispute), store)
        assert response.status_code == 404, change.__name__
        assert b"private-proof-bytes" not in response.content
        assert store.calls == 1, change.__name__
        assert viewed() == 0, change.__name__
        set_status(dispute, Dispute.Status.OPEN)
        DeliveryRequest.objects.filter(pk=scenario.delivery_request.pk).update(
            sender_id=sender_id
        )
        Deal.objects.filter(pk=scenario.deal.pk).update(traveler_id=traveler_id)


@override_settings(STORAGES=TEST_STORAGES)
def test_route_is_post_only_and_gated_like_its_neighbours(client):
    scenario, dispute, (_proof,) = disputed(client, "dp-gate")
    url = proof_url(dispute)
    neighbour = reverse("admin_console:dispute-evidence", args=(dispute.pk, 1))
    ops = make_staff("dp-gate-ops@example.test", AdminRole.OPS)
    assert signed_in(ops).get(url).status_code == 405

    member = Client()
    member.force_login(scenario.outsider)
    not_verified = Client()
    not_verified.force_login(ops)
    no_role = User.objects.create_user(
        username="dp-gate-none@example.test",
        email="dp-gate-none@example.test",
        password="Sup3rStrongPass!",
        is_staff=True,
    )
    inactive = make_staff("dp-gate-off@example.test", AdminRole.OPS)
    inactive_client = signed_in(inactive)
    User.objects.filter(pk=inactive.pk).update(is_active=False)

    store = _Store()
    for gated in (Client(), member, not_verified, signed_in(no_role), inactive_client):
        expected = gated.get(neighbour)
        response = post(gated, url, store)
        assert response.status_code == expected.status_code
        assert response.status_code in (302, 403)
        assert response.get("Location", "").split("?")[0] == (
            expected.get("Location", "").split("?")[0]
        )
    assert store.calls == 0
    assert viewed() == 0


@override_settings(STORAGES=TEST_STORAGES)
def test_dispute_page_offers_the_proof_only_to_those_who_may_open_it(client):
    scenario, dispute, (proof,) = disputed(client, "dp-page")
    page = reverse("admin_console:dispute-detail", args=(dispute.pk,))
    url = proof_url(dispute)

    def body(user):
        return signed_in(user).get(page).content.decode()

    handlers = [make_staff(f"dp-page-{role}@example.test", role) for role in HANDLER_ROLES]
    for user in handlers:
        html = body(user)
        assert "Product proof" in html
        assert "Every open is audited" in html
        assert "Medicine" in html
        assert f'action="{url}"' in html
        assert proof.object_key not in html
        assert proof_url(dispute, 1) not in html

    support = make_staff("dp-page-support@example.test", AdminRole.SUPPORT)
    make_party_staff(scenario.sender, AdminRole.OPS)
    make_party_staff(scenario.traveler, AdminRole.FINANCE)
    ops = handlers[0]

    def absent(user):
        html = body(user)
        assert "Product proof" not in html
        assert "Every open is audited" not in html
        assert "/proofs/" not in html

    for user in (support, scenario.sender, scenario.traveler):
        absent(user)
    for status in (Dispute.Status.RESOLVED, Dispute.Status.CLOSED):
        set_status(dispute, status)
        absent(ops)
    set_status(dispute, Dispute.Status.UNDER_REVIEW)
    ParcelProof.objects.filter(pk=proof.pk).update(mime_type="text/html")
    absent(ops)
    ParcelProof.objects.filter(pk=proof.pk).delete()
    absent(ops)


@override_settings(STORAGES=TEST_STORAGES)
def test_dispute_page_query_count_does_not_grow_with_proofs(client):
    scenario, dispute, _proofs = disputed(client, "dp-queries")
    staff_client = signed_in(make_staff("dp-queries@example.test", AdminRole.OPS))
    page = reverse("admin_console:dispute-detail", args=(dispute.pk,))

    def count() -> int:
        with CaptureQueriesContext(connection) as queries:
            response = staff_client.get(page)
        assert response.status_code == 200
        return len(queries)

    staff_client.get(page)
    one = count()
    for line_index in range(1, 5):
        _attach_proof(scenario.delivery_request, line_index=line_index)
    five = count()
    assert staff_client.get(page).content.decode().count("Open proof") == 5
    assert one == five


@override_settings(STORAGES=TEST_STORAGES)
def test_a_dispute_does_not_open_the_approval_review_route(client):
    scenario, _dispute, _proofs = disputed(client, "dp-approval")
    staff_client = signed_in(make_staff("dp-approval@example.test", AdminRole.OPS))
    url = reverse(
        "admin_console:request-proof", args=(scenario.delivery_request.pk, 0)
    )
    store = _Store()
    assert post(staff_client, url, store).status_code == 404
    assert store.calls == 0
    assert not AdminAuditLog.objects.filter(action="request.proof_viewed").exists()


@override_settings(STORAGES=TEST_STORAGES)
def test_opening_a_proof_changes_no_record_or_date(client):
    scenario, dispute, (proof,) = disputed(client, "dp-retention")
    staff_client = signed_in(make_staff("dp-retention@example.test", AdminRole.OPS))

    def snapshot():
        return [
            model.objects.values().get(pk=pk)
            for model, pk in (
                (ParcelProof, proof.pk),
                (DeliveryRequest, scenario.delivery_request.pk),
                (Deal, scenario.deal.pk),
                (Dispute, dispute.pk),
            )
        ]

    before = snapshot()
    assert post(staff_client, proof_url(dispute), _Store()).status_code == 200
    assert snapshot() == before
