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
from uuid import uuid4

import pytest
from django.contrib.messages import get_messages
from django.core.cache import cache
from django.test import Client, override_settings
from django.urls import reverse
from django.utils import timezone

from apps.accounts.models import User
from apps.admin_helper import actions
from apps.admin_panel import staff_actions, staff_alerts, worklist
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.finance.models import PaymentAttempt, PaymentOrder, PaymentRefund
from apps.finance.services import RefundNotPermitted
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
    assert "<h1>Parcel approvals</h1>" in body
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
    assert "Decide on this parcel" in html
    assert f'action="{decision_url}"' in html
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
    assert response.status_code == 200
    assert "Deadline check." in response.content.decode()
    assert any(
        "deadline has passed" in str(message).lower()
        and "approval_deadline_passed" not in str(message)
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
    assert "What is inside" in page.content.decode()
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
    assert handled.context.get("approval") is None
    assert client.get(detail + "?status=open").context["next_review_url"] is None


@override_settings(STORAGES=TEST_STORAGES)
def test_review_payment_and_proof_are_withheld_from_non_reviewers():
    scenario, _ = pending_request("pr-review-private")
    support = make_staff("pr-review-support@example.test", AdminRole.SUPPORT)
    client = signed_in(support)
    page = client.get(
        reverse("admin_console:request-detail", args=(scenario.delivery_request.pk,))
    )
    assert page.context.get("approval") is None
    assert page.context["review_payment"] is None
    assert page.context["next_review_url"] is None
    assert "Decide on this parcel" not in page.content.decode()


@override_settings(STORAGES=TEST_STORAGES)
def test_review_requires_a_paid_posting_and_approval_flag():
    scenario, order = pending_request("pr-review-payment-guard")
    ops = make_staff("pr-review-payment-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    detail = reverse("admin_console:request-detail", args=(scenario.delivery_request.pk,))
    PaymentOrder.objects.filter(pk=order.pk).update(paid_at=None)
    page = client.get(detail)
    assert page.context.get("approval") is None
    assert page.context["review_payment"]["paid"] is False
    ParcelRequest.objects.filter(pk=scenario.delivery_request.pk).update(requires_approval=False)
    page = client.get(detail)
    assert page.context.get("approval") is None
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
    assert response.status_code == 200
    assert response.context["queue_url"] == f"{listing}?{query}"
    assert "This field is required." in response.content.decode()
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
    assert response.status_code == 200
    assert response.context["queue_url"] == listing
    assert response.context["approval"]["action"] == decision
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
    assert (
        '<p dir="auto">“&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt;'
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
    assert '<p dir="auto">“' not in client.get(detail).content.decode()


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
    assert "Decide on this parcel" not in page.content.decode()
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
    assert "Decide on this parcel" not in page.content.decode()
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


@override_settings(STORAGES=TEST_STORAGES)
def test_invalid_input_get_and_stale_decision_change_nothing():
    scenario, _order = pending_request("pr-invalid")
    ops = make_staff("pr-invalid-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    pk = scenario.delivery_request.pk
    url = reverse("admin_console:request-approval", args=(pk,))
    assert client.get(url).status_code == 405
    for payload in (
        {"decision": "bogus", "reason": "Valid reason"},
        {"decision": "approve", "reason": "   "},
        {"decision": "approve"},
        {"decision": "reject", "reason": ""},
        {"decision": "approve", "reason": "x" * 501},
    ):
        response = client.post(url, payload)
        assert response.status_code == 200
        if payload.get("reason") == "Valid reason":
            assert "Valid reason" in response.content.decode()
        if payload.get("reason") == "x" * 501:
            assert "x" * 501 in response.content.decode()
    scenario.delivery_request.refresh_from_db()
    assert scenario.delivery_request.status == ParcelRequest.Status.PENDING_APPROVAL
    assert not AdminAuditLog.objects.filter(
        action__startswith="request.approval_"
    ).exists()

    ok = client.post(url, {"decision": "approve", "reason": "Checked declaration."})
    assert ok.status_code == 302
    stale = client.post(url, {"decision": "reject", "reason": "Second try."})
    assert stale.status_code == 200
    assert any(
        "not awaiting approval" in str(message).lower()
        and "approval_not_pending" not in str(message)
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
    for route in ("request-approval", "request-photo"):
        assert route in actions.NEVER
        assert actions.NEVER[route].endswith(".")
        assert route not in actions.CONSOLE_POSTS
        assert route not in actions.registry()


@override_settings(STORAGES=TEST_STORAGES)
def test_approval_page_shows_note_audited_photo_and_post_approval_description():
    from unittest.mock import patch

    from botocore.exceptions import ClientError

    from apps.parcels.approval import decide_approval
    from apps.parcels.models import ParcelMedia

    scenario, _order = pending_request("pr-media")
    pk = scenario.delivery_request.pk
    DeliveryRequest.objects.filter(pk=pk).update(
        handling_notes="Call recipient <script>alert(1)</script>",
        products=[{**PRODUCT, "description": "Sealed laptop <img src=x>"}],
    )
    media = ParcelMedia.objects.create(
        parcel_id=pk,
        uploaded_by=scenario.sender,
        purpose=ParcelMedia.Purpose.ITEM_PHOTO,
        bucket="private-parcel-bucket",
        object_key=f"parcels/secret-{pk}.jpg",
        content_type="image/jpeg",
        bytes=12,
    )
    ops = make_staff("pr-media-ops@example.test", AdminRole.OPS)
    support = make_staff("pr-media-support@example.test", AdminRole.SUPPORT)
    ops_client = signed_in(ops)
    support_client = signed_in(support)
    detail = reverse("admin_console:request-detail", args=(pk,))
    photo_url = reverse("admin_console:request-photo", args=(pk, media.pk))

    html = ops_client.get(detail).content.decode()
    assert "Note to the traveler" in html
    assert "Call recipient &lt;script&gt;alert(1)&lt;/script&gt;" in html
    assert f'action="{photo_url}"' in html
    assert media.object_key not in html
    assert "Open parcel photo" in html

    # Pending parcel photo stays restricted to reviewers.
    assert support_client.post(photo_url).status_code == 404
    assert ops_client.get(photo_url).status_code == 405

    class _PhotoStore:
        def __init__(self, body=b"\xff\xd8\xffabc", err=None):
            self.body = body
            self.err = err

        def get(self, _key):
            if self.err is not None:
                raise self.err
            return self.body

    with patch("apps.core.storage.store_for_bucket", return_value=_PhotoStore()):
        served = ops_client.post(photo_url)
    assert served.status_code == 200
    assert served.content == b"\xff\xd8\xffabc"
    assert served["Cache-Control"] == "private, no-store"
    assert served["Content-Security-Policy"] == "sandbox"
    assert served["X-Content-Type-Options"] == "nosniff"
    assert served["Referrer-Policy"] == "no-referrer"
    log = AdminAuditLog.objects.get(action="request.photo_viewed", target_id=str(media.pk))
    assert log.actor_id == ops.pk
    assert media.object_key not in json.dumps([log.before, log.after, log.metadata, log.reason])

    # Storage outage returns 503 and logs without private data; missing key returns 404.
    outage = RuntimeError("https://secret-endpoint/private-parcel-bucket/secret-key")
    with (
        patch("apps.core.storage.store_for_bucket", return_value=_PhotoStore(err=outage)),
        patch("apps.admin_panel.console_requests.logger.error") as logged,
    ):
        unavailable = ops_client.post(photo_url)
    assert unavailable.status_code == 503
    assert "temporarily unavailable" in unavailable.content.decode().lower()
    log_text = " ".join(str(a) for a in logged.call_args.args)
    assert "secret-endpoint" not in log_text
    assert media.object_key not in log_text
    assert media.bucket not in log_text

    missing = ClientError({"Error": {"Code": "NoSuchKey"}, "ResponseMetadata": {"HTTPStatusCode": 404}}, "GetObject")
    with patch("apps.core.storage.store_for_bucket", return_value=_PhotoStore(err=missing)):
        assert ops_client.post(photo_url).status_code == 404

    # After approval, staff with view_requests can still read escaped product descriptions and open the photo.
    decide_approval(actor=ops, request_id=pk, approve=True, reason="Looks fine.")
    for client_ in (ops_client, support_client):
        after = client_.get(detail).content.decode()
        assert "Sealed laptop &lt;img src=x&gt;" in after
        assert "Call recipient &lt;script&gt;alert(1)&lt;/script&gt;" in after
    with patch("apps.core.storage.store_for_bucket", return_value=_PhotoStore()):
        assert support_client.post(photo_url).status_code == 200


@override_settings(STORAGES=TEST_STORAGES)
def test_target_traveler_staff_cannot_review_or_see_approval_controls():
    from django.core.exceptions import PermissionDenied

    from apps.admin_helper.resources import _request_next
    from apps.parcels.approval import decide_approval

    scenario, _order = pending_request("pr-target")
    pk = scenario.delivery_request.pk
    traveler = make_staff("pr-target-traveler@example.test", AdminRole.OPS)
    ParcelRequest.objects.filter(pk=pk).update(target_traveler_id=traveler.pk)
    scenario.delivery_request.refresh_from_db()

    assert "waiting for staff approval" in _request_next(scenario.delivery_request)
    assert worklist.alert_cases(traveler)["parcel_approvals"] == []
    assert worklist.work_item("parcel_approvals", traveler).count == 0

    with pytest.raises(PermissionDenied):
        decide_approval(actor=traveler, request_id=pk, approve=True, reason="Self.")

    client = signed_in(traveler)
    listing = client.get(reverse("admin_console:requests"), {"status": "pending_approval"})
    assert scenario.delivery_request.tracking_number not in listing.content.decode()
    detail_html = client.get(reverse("admin_console:request-detail", args=(pk,))).content.decode()
    assert "Decide on this parcel" not in detail_html
    assert reverse("admin_console:request-approval", args=(pk,)) not in detail_html
    assert "addressed to you" in detail_html
    assert (
        client.post(
            reverse("admin_console:request-approval", args=(pk,)),
            {"decision": "approve", "reason": "Self."},
        ).status_code
        == 403
    )


@override_settings(STORAGES=TEST_STORAGES)
def test_requests_filter_hides_pending_approval_from_support():
    pending_request("pr-filter")
    support = make_staff("pr-filter-support@example.test", AdminRole.SUPPORT)
    ops = make_staff("pr-filter-ops@example.test", AdminRole.OPS)
    listing = reverse("admin_console:requests")
    assert 'value="pending_approval"' not in signed_in(support).get(listing).content.decode()
    assert 'value="pending_approval"' in signed_in(ops).get(listing).content.decode()
    assert signed_in(support).get(listing, {"status": "pending_approval"}).status_code == 403


@override_settings(STORAGES=TEST_STORAGES)
def test_approval_list_splits_waiting_and_decided_and_gates_money_and_names():
    from apps.parcels.approval import decide_approval

    older, _ = pending_request("pr-list-older")
    newer, _ = pending_request("pr-list-newer")
    gone, _ = pending_request("pr-list-gone")
    PaymentOrder.objects.filter(delivery_request=older.delivery_request).update(
        paid_at=timezone.now() - timedelta(hours=5)
    )
    ops = make_staff("pr-list-ops@example.test", AdminRole.OPS)
    owner = make_staff("pr-list-owner@example.test", AdminRole.SUPER_ADMIN)
    decide_approval(
        actor=ops, request_id=gone.delivery_request.pk, approve=False, reason="Not allowed."
    )
    listing = reverse("admin_console:requests")
    query = {"status": "pending_approval"}

    page = signed_in(ops).get(listing, query)
    waiting, decided = page.context["sections"]
    assert (waiting["heading"], decided["heading"]) == ("Waiting", "Decided")
    numbers = [row["cells"][0]["secondary"] for row in waiting["table"]["rows"]]
    assert numbers == [
        older.delivery_request.tracking_number,
        newer.delivery_request.tracking_number,
    ]
    [row] = decided["table"]["rows"]
    cells = row["cells"]
    assert cells[0]["secondary"] == gone.delivery_request.tracking_number
    assert cells[2]["primary"] == "Electronics, laptops"
    assert (cells[4]["primary"], cells[4]["tone"]) == ("Rejected", "bad")
    assert cells[4]["secondary"] == f"Today, {ops.email}"
    # OPS may not read payment amounts: the words only, in a column without a sum.
    assert cells[3]["label"] == "Payment"
    assert cells[3]["primary"] == "Refund pending"
    html = page.content.decode()
    assert "€" not in html
    assert "Not allowed." not in html

    waiting, decided = signed_in(owner).get(listing, query).context["sections"]
    money = waiting["table"]["rows"][0]["cells"][3]
    order = PaymentOrder.objects.get(delivery_request=older.delivery_request)
    assert money["label"] == "Sender paid"
    assert money["primary"] == f"€{order.amount_eur_cents / 100:,.2f}"
    assert money["secondary"] == "Held by Wassla"

    AdminAuditLog.objects.filter(action="request.approval_rejected").delete()
    [waiting] = signed_in(ops).get(listing, query).context["sections"]
    assert len(waiting["table"]["rows"]) == 2


@override_settings(STORAGES=TEST_STORAGES)
def test_approval_list_adds_no_query_per_row():
    from django.db import connection
    from django.test.utils import CaptureQueriesContext

    pending_request("pr-count-first")
    ops = make_staff("pr-count-ops@example.test", AdminRole.OPS)
    client = signed_in(ops)
    listing = reverse("admin_console:requests")

    def queries() -> int:
        with CaptureQueriesContext(connection) as seen:
            assert client.get(listing, {"status": "pending_approval"}).status_code == 200
        return len(seen)

    queries()
    one = queries()
    pending_request("pr-count-second")
    pending_request("pr-count-third")
    assert queries() == one


@override_settings(STORAGES=TEST_STORAGES)
def test_approval_page_counts_the_queue_and_gates_amounts():
    first, _ = pending_request("pr-place-first")
    second, _ = pending_request("pr-place-second")
    PaymentOrder.objects.filter(delivery_request=first.delivery_request).update(
        paid_at=timezone.now() - timedelta(hours=5)
    )
    ops = make_staff("pr-place-ops@example.test", AdminRole.OPS)
    owner = make_staff("pr-place-owner@example.test", AdminRole.SUPER_ADMIN)
    detail = reverse("admin_console:request-detail", args=(first.delivery_request.pk,))
    listing = reverse("admin_console:requests")

    page = signed_in(ops).get(detail + "?status=pending_approval")
    assert page.context["place"] == {"position": 1, "total": 2}
    assert page.context["next_url"] == (
        reverse("admin_console:request-detail", args=(second.delivery_request.pk,))
        + "?status=pending_approval"
    )
    html = page.content.decode()
    assert "1 of 2 waiting" in html and "Parcel approvals</a>" in html
    assert page.context["queue_url"] == listing + "?status=pending_approval"
    # OPS may not read payment amounts.
    assert page.context["price"] is None and page.context["finance"]["orders"] == []
    assert "Reject and give" not in html
    assert "Reject and start full refund" in html
    assert "If the date passes first" in html

    order = PaymentOrder.objects.get(delivery_request=first.delivery_request)
    html = signed_in(owner).get(detail).content.decode()
    paid = f"€{order.amount_eur_cents / 100:,.2f}"
    assert f"Reject and give {paid} back" in html
    assert "Parcels</a>" in html


@override_settings(STORAGES=TEST_STORAGES)
def test_approval_page_says_why_a_parcel_was_hidden():
    scenario, _ = pending_request("pr-hidden")
    ops = make_staff("pr-hidden-ops@example.test", AdminRole.OPS)
    DeliveryRequest.objects.filter(pk=scenario.delivery_request.pk).update(
        hidden_at=timezone.now(), hidden_by=ops, hidden_reason="Looks like a repeat."
    )
    html = signed_in(ops).get(
        reverse("admin_console:request-detail", args=(scenario.delivery_request.pk,))
    ).content.decode()
    assert "Hidden by staff" in html
    assert "Reason (internal): Looks like a repeat." in html


@override_settings(STORAGES=TEST_STORAGES)
def test_a_payment_awaiting_approval_offers_no_refund():
    """`request_refund`, the payment page, the refund page and the AI helper give one answer."""
    scenario, order = pending_request("pr-refund")
    attempt = order.attempts.get(status=PaymentAttempt.Status.SUCCEEDED)
    owner = make_staff("pr-refund-owner@example.test", AdminRole.SUPER_ADMIN)
    client = signed_in(owner)
    refund_url = reverse("admin_console:refund-new", args=(attempt.pk,))
    words = "awaiting approval cannot be refunded by staff"
    fields = {
        "amount_eur_cents": 100,
        "refund_reason": PaymentRefund.Reason.ADMIN,
    }

    page = client.get(reverse("admin_console:payment-detail", args=(attempt.pk,)))
    assert refund_url not in page.content.decode()
    assert words in page.content.decode()
    assert words in client.get(refund_url).content.decode()
    with pytest.raises(RefundNotPermitted, match=words):
        staff_actions.request_refund(
            actor=owner, attempt_id=attempt.pk, amount_eur_cents=100,
            reason=fields["refund_reason"], idempotency_key=str(uuid4()),
        )
    with pytest.raises(actions.Refused, match=words):
        actions._refund_check(owner, attempt, fields, "Sender asked")

    # Once the parcel is approved the same payment offers its refund again.
    ParcelRequest.objects.filter(pk=scenario.delivery_request.pk).update(
        status=ParcelRequest.Status.OPEN
    )
    page = client.get(reverse("admin_console:payment-detail", args=(attempt.pk,)))
    assert refund_url in page.content.decode()
    actions._refund_check(owner, attempt, fields, "Sender asked")
