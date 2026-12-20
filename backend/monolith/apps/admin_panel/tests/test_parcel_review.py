"""Staff review of paid parcels awaiting approval (parcel approval).

The work list queue, the filtered requests list, the request page card, the
POST-only decision route and the staff alert entry, with the domain service as
the authority for every decision.
"""

from __future__ import annotations

import json
from datetime import datetime, timedelta
from datetime import timezone as dt_timezone
from html import escape
from urllib.parse import urlencode

import pytest
from django.contrib.messages import get_messages
from django.core.cache import cache
from django.test import Client, override_settings
from django.urls import reverse
from django.utils import timezone

from apps.accounts.models import User
from apps.admin_helper import actions
from apps.admin_panel import staff_alerts, worklist
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.finance.models import PaymentOrder, PaymentRefund
from apps.finance.tests.factories import build_scenario, pay_posting_in_full
from apps.notifications import outbox
from apps.notifications.models import OutboundMessage
from apps.parcels.models import DeliveryRequest, ParcelRequest

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("simulated_stripe")]

#: 08:00 in Algiers: before the daily summary hour, so only urgent mail can go out.
MORNING = datetime(2026, 12, 14, 7, 0, tzinfo=dt_timezone.utc)

TEST_STORAGES = {
    "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
    "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
}

PRODUCT = {
    "category": "electronics",
    "category_labels": {"en": "Electronics", "fr": "Électronique", "ar": "إلكترونيات"},
    "subcategory": "laptops",
    "subcategory_labels": {"en": "Laptops", "fr": "Ordinateurs portables", "ar": "حواسيب محمولة"},
    "quantity": 2,
    "total_weight_kg": "3.50",
    "total_value_eur_cents": 42000,
}


def make_staff(email: str, role: str) -> User:
    user = User.objects.create_user(
        username=email, email=email, password="Sup3rStrongPass!", is_staff=True
    )
    assign_admin_roles(user, (role,))
    return user


def signed_in(user: User) -> Client:
    client = Client()
    staff_login(client, user)
    return client


def pending_request(prefix: str):
    scenario = build_scenario(prefix=prefix, open_request=False)
    request_id = scenario.delivery_request.pk
    ParcelRequest.objects.filter(pk=request_id).update(requires_approval=True)
    order = pay_posting_in_full(scenario.delivery_request)
    DeliveryRequest.objects.filter(pk=request_id).update(products=[PRODUCT])
    scenario.delivery_request.refresh_from_db()
    order.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.PENDING_APPROVAL
    return scenario, order


@override_settings(STORAGES=TEST_STORAGES)
def test_worklist_queue_and_list_visibility_by_role():
    scenario, order = pending_request("pr-queue")
    ops = make_staff("pr-queue-ops@example.test", AdminRole.OPS)
    support = make_staff("pr-queue-support@example.test", AdminRole.SUPPORT)

    item = worklist.work_item("parcel_approvals", ops)
    assert item is not None
    assert item.title == "Paid parcels awaiting approval"
    assert item.permission == ("manage_requests",)
    assert item.queue_type is None
    assert item.count == 1
    assert item.severity == worklist.URGENT
    assert item.oldest_waiting_since == order.paid_at
    assert item.url == reverse("admin_console:requests") + "?status=pending_approval"
    assert worklist.work_item("parcel_approvals", support) is None
    assert "parcel_approvals" not in worklist.alert_cases(support)
    assert worklist.alert_cases(ops)["parcel_approvals"] == [
        (str(scenario.delivery_request.pk), order.paid_at)
    ]

    ops_client = signed_in(ops)
    support_client = signed_in(support)
    listing = reverse("admin_console:requests")
    ok = ops_client.get(listing, {"status": "pending_approval"})
    assert ok.status_code == 200
    body = ok.content.decode()
    assert "Paid parcels awaiting approval" in body
    assert scenario.delivery_request.tracking_number in body
    assert ops_client.get(listing, {"status": "open"}).status_code == 200
    assert support_client.get(listing, {"status": "pending_approval"}).status_code == 403
    assert support_client.get(listing).status_code == 200


@override_settings(STORAGES=TEST_STORAGES)
def test_request_detail_shows_review_card_and_blocks_expired_approval():
    scenario, _order = pending_request("pr-detail")
    ops = make_staff("pr-detail-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    pk = scenario.delivery_request.pk
    detail = reverse("admin_console:request-detail", args=(pk,))
    decision_url = reverse("admin_console:request-approval", args=(pk,))

    html = client.get(detail).content.decode()
    tracking_number = scenario.delivery_request.tracking_number
    assert "Paid parcel awaiting approval" in html
    assert "Electronics" in html and "Laptops" in html
    assert "Quantity" in html and "<dd>2</dd>" in html
    assert "3.50" in html and "420" in html
    assert tracking_number in html
    assert 'name="reason"' in html
    assert 'value="approve"' in html and 'value="reject"' in html
    assert "full refund" in html.lower()
    assert "original payment source" in html.lower()
    assert "disabled" not in html.split('value="approve"')[1].split(">")[0]

    ParcelRequest.objects.filter(pk=pk).update(
        deadline_at=timezone.now() - timedelta(hours=1)
    )
    html = client.get(detail).content.decode()
    assert "Deadline passed" in html
    assert "disabled" in html.split('value="approve"')[1].split(">")[0]

    response = client.post(
        decision_url, {"decision": "approve", "reason": "Deadline check."}
    )
    assert response.status_code == 302
    assert any(
        "approval_deadline_passed" in str(message)
        for message in get_messages(response.wsgi_request)
    )
    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.PENDING_APPROVAL
    assert not AdminAuditLog.objects.filter(
        action__startswith="request.approval_"
    ).exists()


@pytest.mark.parametrize("decision", ["approve", "reject"])
@override_settings(STORAGES=TEST_STORAGES)
def test_review_shows_payment_and_next_eligible_filtered_parcel(decision):
    first, _ = pending_request("pr-next-first")
    second, _ = pending_request("pr-next-second")
    third, _ = pending_request("pr-next-third")
    outside, _ = pending_request("pr-next-outside")
    for scenario in (first, second, third):
        DeliveryRequest.objects.filter(pk=scenario.delivery_request.pk).update(
            title="Winter review"
        )
    DeliveryRequest.objects.filter(pk=outside.delivery_request.pk).update(
        title="Other parcel"
    )
    ops = make_staff("pr-next-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    pk = first.delivery_request.pk
    query = "?q=Winter+review&status=pending_approval&page=1"
    detail = reverse("admin_console:request-detail", args=(pk,))
    decision_url = reverse("admin_console:request-approval", args=(pk,))
    page = client.get(detail + query)
    assert page.context["next_review_url"] is None
    assert page.context["review_payment"]["state"] == "Paid"
    assert "Waiting" in page.content.decode()
    assert "Whole parcel declaration" in page.content.decode()
    assert "Not published" in page.content.decode()
    response = client.post(
        decision_url + query, {"decision": decision, "reason": "Reviewed."}
    )
    assert response["Location"] == detail + query
    handled = client.get(response["Location"])
    next_url = (
        reverse("admin_console:request-detail", args=(second.delivery_request.pk,))
        + query
    )
    assert handled.context["next_review_url"] == next_url
    assert escape(next_url, quote=True) in handled.content.decode()
    assert handled.context["queue_url"] == reverse("admin_console:requests") + query
    assert handled.context["review_payment"]["refunds"] == (
        ["Pending"] if decision == "reject" else []
    )
    assert handled.context["approval"] is None
    assert client.get(detail + "?status=open").context["next_review_url"] is None


@override_settings(STORAGES=TEST_STORAGES)
def test_review_payment_and_proof_are_withheld_from_non_reviewers():
    scenario, _ = pending_request("pr-review-private")
    support = make_staff("pr-review-support@example.test", AdminRole.SUPPORT)
    client = signed_in(support)
    page = client.get(
        reverse("admin_console:request-detail", args=(scenario.delivery_request.pk,))
    )
    assert page.context["approval"] is None
    assert page.context["review_payment"] is None
    assert page.context["next_review_url"] is None
    assert "Whole parcel declaration" not in page.content.decode()


@override_settings(STORAGES=TEST_STORAGES)
def test_review_requires_a_paid_posting_and_approval_flag():
    scenario, order = pending_request("pr-review-payment-guard")
    ops = make_staff("pr-review-payment-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    detail = reverse("admin_console:request-detail", args=(scenario.delivery_request.pk,))
    PaymentOrder.objects.filter(pk=order.pk).update(paid_at=None)
    page = client.get(detail)
    assert page.context["approval"] is None
    assert page.context["review_payment"]["paid"] is False
    ParcelRequest.objects.filter(pk=scenario.delivery_request.pk).update(requires_approval=False)
    page = client.get(detail)
    assert page.context["approval"] is None
    assert page.context["review_payment"] is None


@override_settings(STORAGES=TEST_STORAGES)
def test_settings_only_staff_cannot_open_parcel_review():
    from django.contrib.auth.models import Group, Permission

    from apps.admin_panel.permissions import admin_permission

    scenario, _ = pending_request("pr-settings-only")
    staff = User.objects.create_user(
        username="pr-settings-only@example.test",
        email="pr-settings-only@example.test",
        is_staff=True,
    )
    group = Group.objects.create(name="Parcel review test settings only")
    app_label, codename = admin_permission("view_settings").split(".", 1)
    group.permissions.add(
        Permission.objects.get(content_type__app_label=app_label, codename=codename)
    )
    staff.groups.add(group)
    client = signed_in(staff)
    pk = scenario.delivery_request.pk
    assert (
        client.get(reverse("admin_console:request-detail", args=(pk,))).status_code
        == 403
    )
    assert (
        client.post(reverse("admin_console:request-proof", args=(pk, 0))).status_code
        == 403
    )
    assert (
        client.post(
            reverse("admin_console:request-approval", args=(pk,)),
            {"decision": "approve", "reason": "No access."},
        ).status_code
        == 403
    )


@override_settings(STORAGES=TEST_STORAGES)
def test_paid_parcel_preserves_valid_queue_filters_through_review():
    scenario, _order = pending_request("pr-continuity")
    ops = make_staff("pr-continuity-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    pk = scenario.delivery_request.pk
    query = urlencode({
        "q": scenario.delivery_request.tracking_number,
        "status": "pending_approval",
        "page": "1",
        "user_id": scenario.delivery_request.sender_id,
    })
    listing = reverse("admin_console:requests")
    detail = reverse("admin_console:request-detail", args=(pk,))
    decision = reverse("admin_console:request-approval", args=(pk,))
    page = client.get(f"{listing}?{query}")
    assert page.status_code == 200
    assert escape(f"{detail}?{query}", quote=True) in page.content.decode()
    page = client.get(f"{detail}?{query}")
    html = page.content.decode()
    assert page.context["queue_url"] == f"{listing}?{query}"
    assert escape(f"{decision}?{query}", quote=True) in html
    response = client.post(f"{decision}?{query}", {"decision": "approve", "reason": ""})
    assert response["Location"] == f"{detail}?{query}"
    response = client.post(f"{decision}?{query}", {"decision": "approve", "reason": "Checked."})
    assert response["Location"] == f"{detail}?{query}"
    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.status != ParcelRequest.Status.PENDING_APPROVAL


@override_settings(STORAGES=TEST_STORAGES)
def test_request_queue_context_rejects_untrusted_parameters():
    scenario, _order = pending_request("pr-bad-context")
    ops = make_staff("pr-bad-context-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    pk = scenario.delivery_request.pk
    detail = reverse("admin_console:request-detail", args=(pk,))
    listing = reverse("admin_console:requests")
    decision = reverse("admin_console:request-approval", args=(pk,))
    bad = urlencode({"q": "x" * 201, "status": "https://evil.example", "page": "-1",
                     "user_id": "abc", "next": "https://evil.example"})
    page = client.get(f"{detail}?{bad}")
    assert page.context["queue_url"] == listing
    assert page.context["approval"]["action"] == decision
    response = client.post(f"{decision}?{bad}", {"decision": "invalid"})
    assert response["Location"] == detail
    assert client.get(detail).context["queue_url"] == listing


@override_settings(STORAGES=TEST_STORAGES)
def test_request_detail_shows_escaped_product_description_only():
    scenario, _order = pending_request("pr-desc")
    ops = make_staff("pr-desc-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    pk = scenario.delivery_request.pk
    detail = reverse("admin_console:request-detail", args=(pk,))
    prefix = '<script>alert("x")</script> & <b>bold</b> '
    long_tail = "Z" * (2000 - len(prefix))
    description = prefix + long_tail
    assert len(description) == 2000
    DeliveryRequest.objects.filter(pk=pk).update(
        products=[{**PRODUCT, "description": description}]
    )

    html = client.get(detail).content.decode()
    assert "<dt>Description</dt><dd>" in html
    assert (
        "&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt;"
        " &amp; &lt;b&gt;bold&lt;/b&gt;"
    ) in html
    assert long_tail in html
    assert "<script>alert" not in html
    assert "<b>bold</b>" not in html

    listing = client.get(
        reverse("admin_console:requests"), {"status": "pending_approval"}
    ).content.decode()
    assert "&lt;script&gt;" not in listing
    assert long_tail not in listing

    DeliveryRequest.objects.filter(pk=pk).update(
        products=[{**PRODUCT, "description": "   "}]
    )
    assert "<dt>Description</dt>" not in client.get(detail).content.decode()


@override_settings(STORAGES=TEST_STORAGES)
def test_own_parcel_is_excluded_even_for_a_superuser():
    scenario, _order = pending_request("pr-own")
    sender = scenario.sender
    sender.is_staff = True
    sender.is_superuser = True
    sender.save(update_fields=["is_staff", "is_superuser"])
    assign_admin_roles(sender, (AdminRole.SUPER_ADMIN,), elevate_super_admin=True)
    pk = scenario.delivery_request.pk
    tracking_number = scenario.delivery_request.tracking_number

    assert worklist.alert_cases(sender)["parcel_approvals"] == []
    own_item = worklist.work_item("parcel_approvals", sender)
    assert own_item is not None
    assert own_item.count == 0
    client = signed_in(sender)
    detail = reverse("admin_console:request-detail", args=(pk,))
    page = client.get(detail)
    assert page.status_code == 200
    assert "Paid parcel awaiting approval" not in page.content.decode()
    assert (
        reverse("admin_console:request-approval", args=(pk,))
        not in page.content.decode()
    )
    listing = client.get(
        reverse("admin_console:requests"), {"status": "pending_approval"}
    )
    assert listing.status_code == 200
    assert tracking_number not in listing.content.decode()
    response = client.post(
        reverse("admin_console:request-approval", args=(pk,)),
        {"decision": "approve", "reason": "Self approval."},
    )
    assert response.status_code == 403
    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.PENDING_APPROVAL
    assert not AdminAuditLog.objects.filter(
        action__startswith="request.approval_"
    ).exists()


@override_settings(STORAGES=TEST_STORAGES)
def test_missing_permissions_are_refused():
    scenario, _order = pending_request("pr-perm")
    support = make_staff("pr-perm-support@example.test", AdminRole.SUPPORT)
    finance = make_staff("pr-perm-finance@example.test", AdminRole.FINANCE)
    pk = scenario.delivery_request.pk
    detail = reverse("admin_console:request-detail", args=(pk,))
    decision = reverse("admin_console:request-approval", args=(pk,))
    listing = reverse("admin_console:requests")

    support_client = signed_in(support)
    page = support_client.get(detail)
    assert page.status_code == 200
    assert "Paid parcel awaiting approval" not in page.content.decode()
    assert (
        support_client.post(
            decision, {"decision": "approve", "reason": "Support tries."}
        ).status_code
        == 403
    )

    finance_client = signed_in(finance)
    assert finance_client.get(detail).status_code == 403
    assert (
        finance_client.get(listing, {"status": "pending_approval"}).status_code == 403
    )
    assert (
        finance_client.post(
            decision, {"decision": "approve", "reason": "Finance tries."}
        ).status_code
        == 403
    )
    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.PENDING_APPROVAL
    assert not AdminAuditLog.objects.filter(
        action__startswith="request.approval_"
    ).exists()


def test_invalid_input_get_and_stale_decision_change_nothing():
    scenario, _order = pending_request("pr-invalid")
    ops = make_staff("pr-invalid-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    pk = scenario.delivery_request.pk
    detail = reverse("admin_console:request-detail", args=(pk,))
    url = reverse("admin_console:request-approval", args=(pk,))
    assert client.get(url).status_code == 405
    for payload in (
        {"decision": "bogus", "reason": "Valid reason"},
        {"decision": "approve", "reason": "   "},
        {"decision": "approve"},
        {"decision": "reject", "reason": ""},
    ):
        response = client.post(url, payload)
        assert response.status_code == 302
        assert response["Location"] == detail
    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.PENDING_APPROVAL
    assert not AdminAuditLog.objects.filter(
        action__startswith="request.approval_"
    ).exists()

    ok = client.post(url, {"decision": "approve", "reason": "Checked declaration."})
    assert ok.status_code == 302
    stale = client.post(url, {"decision": "reject", "reason": "Second try."})
    assert stale.status_code == 302
    assert stale["Location"] == detail
    assert any(
        "approval_not_pending" in str(message)
        for message in get_messages(stale.wsgi_request)
    )
    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.OPEN
    assert AdminAuditLog.objects.filter(action="request.approval_approved").count() == 1
    assert not AdminAuditLog.objects.filter(
        action="request.approval_rejected"
    ).exists()
    assert worklist.work_item("parcel_approvals", ops).count == 0


def test_approval_by_ops_staff_publishes_and_audits():
    scenario, order = pending_request("pr-approve")
    ops = make_staff("pr-approve-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    pk = scenario.delivery_request.pk
    detail = reverse("admin_console:request-detail", args=(pk,))
    response = client.post(
        reverse("admin_console:request-approval", args=(pk,)),
        {"decision": "approve", "reason": "Declaration checked."},
    )
    assert response.status_code == 302
    assert response["Location"] == detail
    scenario.delivery_request.refresh_from_db()
    order.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.OPEN
    assert order.status == PaymentOrder.Status.PAID
    assert not PaymentRefund.objects.exists()
    log = AdminAuditLog.objects.get(action="request.approval_approved")
    assert log.actor_id == ops.pk
    assert log.reason == "Declaration checked."
    assert log.before["status"] == ParcelRequest.Status.PENDING_APPROVAL
    assert log.after["status"] == ParcelRequest.Status.OPEN


def test_rejection_by_ops_staff_refunds_in_full_and_audits():
    scenario, order = pending_request("pr-reject")
    ops = make_staff("pr-reject-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    pk = scenario.delivery_request.pk
    detail = reverse("admin_console:request-detail", args=(pk,))
    response = client.post(
        reverse("admin_console:request-approval", args=(pk,)),
        {"decision": "reject", "reason": "Category not allowed."},
    )
    assert response.status_code == 302
    assert response["Location"] == detail
    [message] = list(get_messages(response.wsgi_request))
    assert "full refund" in str(message)
    assert "original payment source" in str(message)
    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.REJECTED
    refund = PaymentRefund.objects.get(reason=PaymentRefund.Reason.APPROVAL_REJECTED)
    assert refund is not None
    log = AdminAuditLog.objects.get(action="request.approval_rejected")
    assert log.actor_id == ops.pk
    assert log.reason == "Category not allowed."
    assert log.before["status"] == ParcelRequest.Status.PENDING_APPROVAL
    assert log.after["status"] == ParcelRequest.Status.REJECTED


@override_settings(FRONTEND_BASE_URL="https://wassla.example")
def test_alerts_include_the_paid_queue_and_never_leak_case_details():
    cache.clear()
    scenario, order = pending_request("pr-alert")
    ops = make_staff("pr-alert-ops@example.test", AdminRole.OPS)
    cases = worklist.alert_cases(ops)
    assert cases["parcel_approvals"] == [
        (str(scenario.delivery_request.pk), order.paid_at)
    ]
    assert staff_alerts.run_due(MORNING) == 1
    [message] = list(
        OutboundMessage.objects.filter(kind=OutboundMessage.Kind.STAFF_ALERT)
    )
    titles = [item["title"] for item in message.context["items"]]
    assert "Paid parcels awaiting approval" in titles
    assert all(
        set(item) == {"title", "count", "waiting_since"}
        for item in message.context["items"]
    )
    context_text = json.dumps(message.context)
    _subject, text, html = outbox.render_parts(message)
    request = scenario.delivery_request
    for secret in (
        request.tracking_number,
        scenario.sender.email,
        "Electronics",
        "Laptops",
        request.title,
    ):
        assert secret not in context_text
        assert secret not in text
        assert secret not in html


def test_helper_never_reaches_the_approval_route():
    assert "request-approval" in actions.NEVER
    assert actions.NEVER["request-approval"].endswith(".")
    assert "request-approval" not in actions.CONSOLE_POSTS
    assert "request-approval" not in actions.registry()
