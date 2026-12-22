"""Work emails to staff: when they are sent, to whom, and what they say."""

from __future__ import annotations

import json
from dataclasses import replace
from datetime import datetime, timedelta
from datetime import timezone as dt_timezone
from html import escape
from unittest.mock import patch
from uuid import uuid4

import pytest
from django.db import connection
from django.test import Client, override_settings
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone

from apps.accounts.models import AccountDeletionRequest, User
from apps.admin_helper.models import AdminHelperKey, PreparedAction
from apps.admin_helper.tests.world import build_world
from apps.admin_panel import staff_alerts, worklist
from apps.admin_panel.models import StaffAlertSetting
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.chat.models import ChatMessage, ChatMessageReport
from apps.discovery.models import ListingReport
from apps.finance.models import (
    PaymentAttempt,
    PayoutAttempt,
    PayoutIdentityReviewAssignment,
    PayoutProviderOperation,
    ScheduledJob,
    TravelerPayoutMethod,
)
from apps.finance.tests.factories import build_scenario, pay_posting_in_full
from apps.kyc.models import KycSubmission
from apps.notifications import outbox
from apps.notifications.models import OutboundMessage
from apps.parcels.models import ParcelRequest
from apps.ratings.models import RatingReport
from apps.trips.models import JourneyLegProof

pytestmark = pytest.mark.django_db

#: 08:00 in Algiers (UTC+1): before the daily summary hour.
MORNING = datetime(2026, 12, 14, 7, 0, tzinfo=dt_timezone.utc)
NINE = datetime(2026, 12, 14, 8, 0, tzinfo=dt_timezone.utc)

ITEM = worklist.WorkItem(
    code="disputes",
    permission=("view_disputes",),
    title="Open disputes",
    hint="",
    next_step="",
    count=1,
    oldest_waiting_since=MORNING - timedelta(hours=1),
    severity=worklist.URGENT,
    route="admin_console:disputes",
    query="",
    queue_type=None,
)
WAITING = replace(ITEM, code="id_checks", title="ID checks to review", severity=worklist.TODAY)


def make_staff(email="owner@example.test", role="super_admin") -> User:
    user = User.objects.create_user(
        username=email, email=email, password="Sup3rStrongPass!", is_staff=True
    )
    assign_admin_roles(user, [role])
    return user


def make_member(email="member@example.test") -> User:
    return User.objects.create_user(
        username=email, email=email, password="Sup3rStrongPass!"
    )


def pending_kyc(user) -> KycSubmission:
    return KycSubmission.objects.create(
        user=user,
        document_type=KycSubmission.DocumentType.PASSPORT,
        idempotency_key=uuid4().hex,
        front_image_key=f"kyc/tests/{uuid4().hex}.jpg",
        status=KycSubmission.Status.PENDING,
    )


def previous_mode(user, mode=StaffAlertSetting.Mode.URGENT_DAILY):
    StaffAlertSetting.objects.create(user=user, mode=mode)


def run(at, *items):
    with patch.object(worklist, "work_items", return_value=list(items)):
        return staff_alerts.run_due(at)


def alerts():
    return list(OutboundMessage.objects.filter(kind=OutboundMessage.Kind.STAFF_ALERT).order_by("pk"))


def test_new_urgent_work_is_emailed_once_and_again_only_when_it_grows():
    staff = make_staff()
    previous_mode(staff)
    assert run(MORNING, ITEM, WAITING) == 1
    [message] = alerts()
    assert message.to_email == staff.email and message.recipient_user_id == staff.pk
    assert message.context == {
        "summary": False,
        "items": [{"title": "Open disputes", "count": 1, "waiting_since": "2026-12-14T06:00:00+00:00"}],
    }
    # Checked again too soon: nothing is computed.
    assert run(MORNING + timedelta(minutes=1), replace(ITEM, count=5)) == 0
    # The same urgent work: no second email.
    assert run(MORNING + timedelta(minutes=10), ITEM) == 0
    # More of it, but within 30 minutes of the last email: held...
    assert run(MORNING + timedelta(minutes=20), replace(ITEM, count=2)) == 0
    # ...and sent once the gap has passed.
    assert run(MORNING + timedelta(minutes=31), replace(ITEM, count=2)) == 1
    assert [m.context["items"][0]["count"] for m in alerts()] == [1, 2]


def test_work_that_clears_and_comes_back_is_emailed_again():
    staff = make_staff()
    previous_mode(staff)
    run(MORNING, ITEM)
    assert run(MORNING + timedelta(minutes=10)) == 0
    assert run(MORNING + timedelta(minutes=40), ITEM) == 1


def test_waiting_work_is_not_urgent_and_waits_for_the_summary():
    staff = make_staff()
    previous_mode(staff)
    assert run(MORNING, WAITING) == 0
    nine = datetime(2026, 12, 14, 8, 0, tzinfo=dt_timezone.utc)
    assert run(nine, WAITING) == 1
    [summary] = alerts()
    assert summary.context["summary"] is True
    assert summary.key.endswith(":daily:2026-12-14")
    # One summary a day.
    assert run(nine + timedelta(hours=3), WAITING) == 0
    assert run(nine + timedelta(days=1), WAITING) == 1


def test_no_summary_on_a_day_with_nothing_waiting():
    staff = make_staff()
    previous_mode(staff)
    nine = datetime(2026, 12, 14, 8, 0, tzinfo=dt_timezone.utc)
    assert run(nine) == 0
    assert StaffAlertSetting.objects.get().last_summary_on.isoformat() == "2026-12-14"
    assert run(nine + timedelta(hours=1), WAITING) == 0


@pytest.mark.parametrize(
    ("mode", "expected"),
    [
        (StaffAlertSetting.Mode.OFF, 0),
        (StaffAlertSetting.Mode.URGENT, 1),
        (StaffAlertSetting.Mode.URGENT_DAILY, 2),
    ],
)
def test_each_mode(mode, expected):
    staff = make_staff()
    StaffAlertSetting.objects.create(user=staff, mode=mode)
    nine = datetime(2026, 12, 14, 8, 0, tzinfo=dt_timezone.utc)
    assert run(nine, ITEM, WAITING) == expected


def test_only_active_staff_are_emailed():
    owner = make_staff()
    previous_mode(owner)
    User.objects.create_user(username="m@example.test", email="m@example.test", password="Sup3rStrongPass!")
    banned = make_staff("banned@example.test", "ops")
    banned.is_banned = True
    banned.save(update_fields=["is_banned"])
    run(MORNING, ITEM)
    assert [m.to_email for m in alerts()] == ["owner@example.test"]


def test_the_real_work_list_is_read_for_each_role():
    """Unpatched: a Support member's empty work list sends nothing."""

    make_staff("support@example.test", "support")
    assert staff_alerts.run_due(MORNING) == 0
    assert StaffAlertSetting.objects.get().last_checked_at == MORNING


@pytest.mark.parametrize("language", ["en", "fr", "ar"])
@override_settings(FRONTEND_BASE_URL="https://wassla.example")
def test_the_email_names_queues_and_links_the_console(language):
    message = OutboundMessage(
        kind=OutboundMessage.Kind.STAFF_ALERT,
        language=language,
        context={
            "summary": False,
            "items": [
                {"title": "Open disputes", "count": 2, "waiting_since": "2026-12-14T06:00:00+00:00"},
                {"title": "Failed transactional email", "count": 1, "waiting_since": ""},
            ],
        },
    )
    subject, text, html = outbox.render_parts(message)
    assert "Open disputes" in text and "Failed transactional email" in text
    assert "https://wassla.example/admin/" in html
    if language == "en":
        assert subject == "Wassla: work needs you now"
        assert "2 waiting, the oldest since 14 December 2026" in text
        assert "1 waiting" in text


# --- immediate work emails ---------------------------------------------------------


def test_default_mode_only_applies_when_the_setting_is_missing():
    owner = make_staff("owner@example.test", "super_admin")
    support = make_staff("support@example.test", "support")
    urgent_owner = make_staff("urgent-owner@example.test", "super_admin")
    previous_mode(urgent_owner, StaffAlertSetting.Mode.URGENT)
    support_immediate = make_staff("support-immediate@example.test", "support")
    previous_mode(support_immediate, StaffAlertSetting.Mode.IMMEDIATE_DAILY)
    assert StaffAlertSetting.default_mode(owner) == StaffAlertSetting.Mode.IMMEDIATE_DAILY
    assert StaffAlertSetting.default_mode(support) == StaffAlertSetting.Mode.URGENT_DAILY

    pending_kyc(make_member())
    assert staff_alerts.run_due(MORNING) == 1
    assert StaffAlertSetting.objects.get(user=owner).mode == StaffAlertSetting.Mode.IMMEDIATE_DAILY
    assert StaffAlertSetting.objects.get(user=support).mode == StaffAlertSetting.Mode.URGENT_DAILY
    assert StaffAlertSetting.objects.get(user=urgent_owner).mode == StaffAlertSetting.Mode.URGENT
    assert (
        StaffAlertSetting.objects.get(user=support_immediate).mode
        == StaffAlertSetting.Mode.IMMEDIATE_DAILY
    )


def test_immediate_emails_new_work_every_pass_outside_urgency_and_cooldown():
    staff = make_staff()
    member = make_member()
    first = pending_kyc(member)
    assert staff_alerts.run_due(MORNING) == 1
    setting = StaffAlertSetting.objects.get(user=staff)
    assert setting.mode == StaffAlertSetting.Mode.IMMEDIATE_DAILY
    assert setting.last_checked_at == MORNING
    assert setting.notified == {"id_checks": [str(first.pk)]}
    [message] = alerts()
    assert message.key.startswith(f"staff_alert:{staff.pk}:immediate:")
    assert message.context == {
        "immediate": True,
        "summary": False,
        "items": [
            {
                "title": "ID checks to review",
                "count": 1,
                "waiting_since": first.created_at.isoformat(),
            }
        ],
    }
    assert set(message.context["items"][0]) == {"title", "count", "waiting_since"}
    # A worker pass seconds later is still checked, and nothing new is sent.
    assert staff_alerts.run_due(MORNING + timedelta(seconds=1)) == 0
    # Non-urgent new work is sent at once, without waiting for the 5-minute
    # check or the 30-minute urgent gap.
    second = pending_kyc(member)
    soon = MORNING + timedelta(seconds=2)
    assert staff_alerts.run_due(soon) == 1
    messages = alerts()
    assert len(messages) == 2
    assert messages[1].context["items"] == [
        {
            "title": "ID checks to review",
            "count": 1,
            "waiting_since": second.created_at.isoformat(),
        }
    ]
    setting.refresh_from_db()
    assert setting.notified == {
        "id_checks": sorted([str(first.pk), str(second.pk)])
    }


def test_immediate_tracks_identity_sets_across_replacement_clearing_and_restarts():
    make_staff()
    member = make_member()
    first = pending_kyc(member)
    assert staff_alerts.run_due(MORNING) == 1
    setting = StaffAlertSetting.objects.get()
    assert setting.notified == {"id_checks": [str(first.pk)]}

    # Same count, different case: the new identity is sent.
    KycSubmission.objects.filter(pk=first.pk).update(status=KycSubmission.Status.REJECTED)
    second = pending_kyc(member)
    assert staff_alerts.run_due(MORNING + timedelta(minutes=1)) == 1
    setting.refresh_from_db()
    assert setting.notified == {"id_checks": [str(second.pk)]}
    assert alerts()[1].context["items"][0]["count"] == 1

    # Clearing leaves no active identity; the same queue is quiet.
    KycSubmission.objects.filter(pk=second.pk).update(status=KycSubmission.Status.APPROVED)
    assert staff_alerts.run_due(MORNING + timedelta(minutes=2)) == 0
    setting.refresh_from_db()
    assert setting.notified == {}

    # A later case is new again after a restart (state lives in the row).
    third = pending_kyc(member)
    assert staff_alerts.run_due(MORNING + timedelta(minutes=3)) == 1
    setting.refresh_from_db()
    assert setting.notified == {"id_checks": [str(third.pk)]}
    assert staff_alerts.run_due(MORNING + timedelta(minutes=4)) == 0


def test_immediate_groups_new_cases_once_per_staff_and_respects_role_queues():
    owner = make_staff("owner@example.test", "super_admin")
    trust = make_staff("trust@example.test", "trust_verification")
    finance = make_staff("finance@example.test", "finance")
    for staff in (trust, finance):
        previous_mode(staff, StaffAlertSetting.Mode.IMMEDIATE_DAILY)
    member = make_member()
    pending_kyc(member)
    pending_kyc(member)
    AccountDeletionRequest.objects.create(user=member)
    ScheduledJob.objects.create(
        key="immediate-job",
        kind=ScheduledJob.Kind.OFFER_EXPIRY,
        run_at=timezone.now(),
        status=ScheduledJob.Status.FAILED,
        completed_at=timezone.now(),
    )
    assert staff_alerts.run_due(MORNING) == 3
    by_email = {message.to_email: message for message in alerts()}
    assert set(by_email) == {owner.email, trust.email, finance.email}

    def titles(message):
        return {item["title"]: item["count"] for item in message.context["items"]}

    assert titles(by_email[owner.email]) == {
        "ID checks to review": 2,
        "Account deletion requests": 1,
        "Background jobs needing attention": 1,
    }
    assert titles(by_email[trust.email]) == {
        "ID checks to review": 2,
        "Account deletion requests": 1,
    }
    assert titles(by_email[finance.email]) == {
        "Background jobs needing attention": 1,
    }
    assert len(alerts()) == 3
    assert staff_alerts.run_due(MORNING + timedelta(seconds=1)) == 0


def test_immediate_mode_includes_the_daily_summary():
    make_staff()
    member = make_member()
    pending_kyc(member)
    assert staff_alerts.run_due(MORNING) == 1
    assert staff_alerts.run_due(NINE) == 1
    messages = alerts()
    assert len(messages) == 2
    summary = messages[1]
    assert summary.context["summary"] is True
    assert "immediate" not in summary.context
    assert summary.key.endswith(":daily:2026-12-14")
    assert summary.context["items"][0]["count"] == 1
    assert staff_alerts.run_due(NINE + timedelta(hours=1)) == 0


def test_immediate_rolls_back_setting_and_outbox_when_arming_fails():
    staff = make_staff()
    previous_mode(staff, StaffAlertSetting.Mode.IMMEDIATE_DAILY)
    pending_kyc(make_member())
    with patch.object(staff_alerts, "enqueue_message", side_effect=RuntimeError("outbox down")):
        with pytest.raises(RuntimeError):
            staff_alerts.run_due(MORNING)
    setting = StaffAlertSetting.objects.get(user=staff)
    assert setting.notified == {}
    assert setting.last_checked_at is None
    assert alerts() == []
    assert not ScheduledJob.objects.filter(kind=ScheduledJob.Kind.OUTBOUND_MESSAGE).exists()
    assert staff_alerts.run_due(MORNING) == 1


def test_alert_cases_exclude_own_cases_and_alert_traffic_but_the_dashboard_keeps_them():
    owner = make_staff("owner@example.test", "super_admin")
    member = make_member()
    own_kyc = pending_kyc(owner)
    other_kyc = pending_kyc(member)
    cases = worklist.alert_cases(owner)
    assert cases["id_checks"] == [(str(other_kyc.pk), other_kyc.created_at)]
    assert worklist.work_item("id_checks", owner).count == 2

    OutboundMessage.objects.create(
        key="mail:own",
        kind=OutboundMessage.Kind.KYC_STATUS,
        to_email=owner.email,
        recipient_user=owner,
        status=OutboundMessage.Status.FAILED,
    )
    staff_alert_mail = OutboundMessage.objects.create(
        key="mail:staff-alert",
        kind=OutboundMessage.Kind.STAFF_ALERT,
        to_email=member.email,
        status=OutboundMessage.Status.FAILED,
    )
    other_mail = OutboundMessage.objects.create(
        key="mail:other",
        kind=OutboundMessage.Kind.KYC_STATUS,
        to_email=member.email,
        status=OutboundMessage.Status.FAILED,
    )
    now = timezone.now()
    ScheduledJob.objects.create(
        key="job:outbound",
        kind=ScheduledJob.Kind.OUTBOUND_MESSAGE,
        payload={"message_id": staff_alert_mail.pk},
        run_at=now,
        status=ScheduledJob.Status.FAILED,
        completed_at=now,
    )
    other_mail_job = ScheduledJob.objects.create(
        key="job:mail",
        kind=ScheduledJob.Kind.OUTBOUND_MESSAGE,
        payload={"message_id": other_mail.pk},
        run_at=now,
        status=ScheduledJob.Status.FAILED,
        completed_at=now,
    )
    other_job = ScheduledJob.objects.create(
        key="job:other",
        kind=ScheduledJob.Kind.OFFER_EXPIRY,
        run_at=now,
        status=ScheduledJob.Status.FAILED,
        completed_at=now,
    )
    malformed_job = ScheduledJob.objects.create(
        key="job:malformed",
        kind=ScheduledJob.Kind.OUTBOUND_MESSAGE,
        payload={"message_id": "not-a-number"},
        run_at=now,
        status=ScheduledJob.Status.FAILED,
        completed_at=now,
    )
    cases = worklist.alert_cases(owner)
    assert [identity for identity, _since in cases["email"]] == [str(other_mail.pk)]
    assert sorted(identity for identity, _since in cases["jobs"]) == sorted(
        [str(other_mail_job.pk), str(other_job.pk), str(malformed_job.pk)]
    )
    assert all(identity != str(own_kyc.pk) for identity, _since in cases["id_checks"])


@pytest.mark.usefixtures("simulated_stripe")
@override_settings(FRONTEND_BASE_URL="https://wassla.example")
def test_alert_cases_cover_every_queue_and_keep_distinct_identities(monkeypatch):
    world = build_world(prefix="alerts")
    owner = make_staff("alerts-owner@example.test", "super_admin")
    other = make_staff("alerts-other@example.test", "super_admin")
    extra = make_member("extra@example.test")
    now = timezone.now()
    pending = build_scenario(prefix="alerts-pending", open_request=False)
    ParcelRequest.objects.filter(pk=pending.delivery_request.pk).update(
        requires_approval=True
    )
    posting_order = pay_posting_in_full(pending.delivery_request)
    pending.delivery_request.refresh_from_db()
    posting_order.refresh_from_db()
    assert pending.delivery_request.status == ParcelRequest.Status.PENDING_APPROVAL

    proof = JourneyLegProof.objects.create(
        leg=world.journey.legs.order_by("position").first(),
        bucket="test",
        object_key="proofs/alerts.jpg",
        status=JourneyLegProof.Status.PENDING,
    )
    message = ChatMessage.objects.order_by("pk").first()
    ChatMessageReport.objects.create(
        message=message, reporter=world.traveler, reason=ChatMessageReport.Reason.SPAM
    )
    ChatMessageReport.objects.create(
        message=message, reporter=extra, reason=ChatMessageReport.Reason.SCAM
    )
    ChatMessageReport.objects.create(
        message=message, reporter=owner, reason=ChatMessageReport.Reason.OTHER
    )
    ListingReport.objects.create(
        kind=ListingReport.Kind.PROFILE,
        target_id=world.sender.pk,
        subject=world.sender,
        reporter=world.traveler,
        reason=ListingReport.Reason.SPAM,
    )
    ListingReport.objects.create(
        kind=ListingReport.Kind.PROFILE,
        target_id=world.sender.pk,
        subject=world.sender,
        reporter=extra,
        reason=ListingReport.Reason.OTHER,
    )
    ListingReport.objects.create(
        kind=ListingReport.Kind.PROFILE,
        target_id=owner.pk,
        subject=owner,
        reporter=extra,
        reason=ListingReport.Reason.FAKE,
    )
    RatingReport.objects.create(
        rating=world.rating, reporter=extra, reason=RatingReport.Reason.OTHER
    )
    deletion = AccountDeletionRequest.objects.create(user=extra)
    failed_mail = OutboundMessage.objects.create(
        key="alerts:failed-mail",
        kind=OutboundMessage.Kind.KYC_STATUS,
        to_email="someone@example.test",
        status=OutboundMessage.Status.FAILED,
    )
    PaymentAttempt.objects.filter(pk=world.payment.pk).update(is_unapplied=True)
    world.payment.refresh_from_db()
    key_owner = AdminHelperKey.objects.create(
        admin=owner,
        kind=AdminHelperKey.Kind.CHANGE,
        key_hash=uuid4().hex,
        hint="own1",
        created_at=now,
        expires_at=now + timedelta(hours=1),
    )
    key_other = AdminHelperKey.objects.create(
        admin=other,
        kind=AdminHelperKey.Kind.CHANGE,
        key_hash=uuid4().hex,
        hint="oth1",
        created_at=now,
        expires_at=now + timedelta(hours=1),
    )
    change = PreparedAction.objects.create(
        admin=owner,
        key=key_owner,
        action="journey.pause",
        target_type="journey",
        target_id=11,
        helper_reason="Review",
        summary="Pause journey",
        created_at=now,
        expires_at=now + timedelta(hours=1),
    )
    PreparedAction.objects.create(
        admin=other,
        key=key_other,
        action="journey.pause",
        target_type="journey",
        target_id=12,
        helper_reason="Review",
        summary="Pause journey",
        created_at=now,
        expires_at=now + timedelta(hours=1),
    )
    submission = KycSubmission.objects.filter(user=world.sender).first()
    assignment = PayoutIdentityReviewAssignment.objects.create(
        traveler=world.sender,
        reviewer=owner,
        kyc_submission=submission,
        assigned_by=owner,
    )
    PayoutIdentityReviewAssignment.objects.create(
        traveler=world.traveler,
        reviewer=other,
        kyc_submission=submission,
        assigned_by=other,
    )
    version = world.payout.active_instruction_version
    payout_attempt = PayoutAttempt.objects.create(
        payout=world.payout,
        sequence=1,
        instruction_version=version,
        amount_eur_cents=world.payout.amount_eur_cents,
        currency=version.currency,
        rail=version.rail,
        provider_mode="test",
        idempotency_key="alerts:unresolved-attempt",
        request_fingerprint="alerts-unresolved",
        status=PayoutAttempt.Status.UNKNOWN,
    )
    operation = PayoutProviderOperation.objects.create(
        attempt=payout_attempt,
        kind="transfer_create",
        account_scope="acct_alerts",
        provider_mode="test",
        sequence=1,
        idempotency_key="alerts:unresolved-operation",
        request_fingerprint="alerts-unresolved",
        status="unknown",
        last_request_at=now,
    )
    monkeypatch.setattr(
        worklist,
        "_providers",
        lambda queue, rows: [
            {"name": "Stripe", "tone": "bad"},
            {"name": "Chargily", "tone": "ok"},
            {"name": "Email", "tone": "bad"},
        ],
    )

    cases = worklist.alert_cases(owner)
    assert set(cases) == set(worklist.CODES)
    method = TravelerPayoutMethod.objects.filter(traveler=world.traveler).first()
    method.refresh_from_db()
    assert cases["payout_methods"] == [
        (str(method.current_version_id), method.current_version.created_at)
    ]
    assert cases["providers"] == [("Stripe", None), ("Email", None)]
    assert cases["reviews"] == [(str(world.rating.pk), world.rating.reports.order_by("created_at").first().created_at)]
    assert cases["chat_reports"] == [(str(message.pk), ChatMessageReport.objects.filter(message=message, status="open").order_by("created_at").first().created_at)]
    assert cases["listing_reports"] == [(f"profile:{world.sender.pk}", ListingReport.objects.filter(kind="profile", target_id=world.sender.pk, status="open").order_by("created_at").first().created_at)]
    assert cases["deletion_requests"] == [(str(deletion.pk), deletion.created_at)]
    assert cases["tickets"] == [(str(proof.pk), proof.created_at)]
    assert cases["email"] == [(str(failed_mail.pk), failed_mail.updated_at)]
    assert cases["helper_changes"] == [(str(change.pk), change.created_at)]
    assert cases["payout_identity"] == [(str(assignment.pk), assignment.created_at)]
    assert cases["disputes"] == [(str(world.dispute.pk), world.dispute.opened_at)]
    assert cases["problems"] == [(str(world.problem.pk), world.problem.escalated_at)]
    assert cases["refunds"] == [(str(world.refund.pk), world.refund.created_at)]
    assert cases["payments"] == [(str(world.payment.pk), world.payment.updated_at)]
    assert cases["payouts"] == [(str(world.payout.pk), world.payout.eligible_at or world.payout.created_at)]
    assert cases["unresolved_payouts"] == [
        (str(world.payout.pk), operation.last_request_at)
    ]
    assert cases["parcel_approvals"] == [
        (str(pending.delivery_request.pk), posting_order.paid_at)
    ]
    assert cases["jobs"] == [(str(world.job.pk), world.job.completed_at)]
    assert cases["id_checks"] == [
        (str(KycSubmission.objects.filter(user=world.sender).first().pk), KycSubmission.objects.filter(user=world.sender).first().created_at)
    ]
    assert all(isinstance(identity, str) for pairs in cases.values() for identity, _ in pairs)


@pytest.mark.usefixtures("simulated_stripe")
def test_alert_cases_use_one_query_per_visible_queue(monkeypatch):
    build_world(prefix="alertsq")
    owner = make_staff("queries-owner@example.test", "super_admin")
    owner.is_superuser = True
    owner.save(update_fields=["is_superuser"])
    monkeypatch.setattr(worklist, "_providers", lambda queue, rows: [])
    with CaptureQueriesContext(connection) as captured:
        cases = worklist.alert_cases(owner)
    assert set(cases) == set(worklist.CODES)
    assert len(captured.captured_queries) == len(worklist.CODES) - 1


@pytest.mark.usefixtures("simulated_stripe")
@override_settings(FRONTEND_BASE_URL="https://wassla.example")
def test_immediate_mail_and_context_carry_no_case_or_person_data():
    world = build_world(prefix="alertspriv")
    owner = make_staff("privacy-owner@example.test", "super_admin")
    assert staff_alerts.run_due(MORNING) == 1
    [message] = alerts()
    assert message.to_email == owner.email
    assert message.language == "en"
    assert set(message.context) == {"immediate", "summary", "items"}
    for item in message.context["items"]:
        assert set(item) == {"title", "count", "waiting_since"}
    context_text = json.dumps(message.context)
    _subject, text, html = outbox.render_parts(message)
    private = [secret for secret in world.secrets if not secret.isdigit()]
    for value in private:
        assert value not in context_text
        assert value not in text
        assert value not in html
    for pk in (world.dispute.pk, world.problem.pk, world.rating.pk, world.refund.pk):
        assert f'"{pk}"' not in context_text


@override_settings(FRONTEND_BASE_URL="https://wassla.example")
def test_immediate_email_uses_nonurgent_wording_and_the_private_console_link():
    message = OutboundMessage(
        kind=OutboundMessage.Kind.STAFF_ALERT,
        language="en",
        context={
            "immediate": True,
            "summary": False,
            "items": [
                {
                    "title": "ID checks to review",
                    "count": 2,
                    "waiting_since": "2026-12-14T06:00:00+00:00",
                }
            ],
        },
    )
    subject, text, html = outbox.render_parts(message)
    assert subject == "Wassla: work needs you now"
    assert "ID checks to review" in text
    assert "These queues have work waiting." in text
    assert "urgent work" not in text.lower()
    assert "https://wassla.example/admin/" in html


@pytest.mark.parametrize(
    ("title", "route", "query"),
    [
        ("Paid parcels awaiting approval", "admin_console:requests", "?status=pending_approval"),
        ("ID checks to review", "admin_console:kyc-queue", "?status=pending"),
        ("Tickets to review", "admin_console:proof-queue", "?status=pending"),
        ("Provider configuration warnings", "admin_console:system", "#providers"),
    ],
)
@override_settings(FRONTEND_BASE_URL="https://wassla.example")
def test_single_staff_alert_opens_the_exact_queue(title, route, query):
    message = OutboundMessage(
        kind=OutboundMessage.Kind.STAFF_ALERT,
        language="ar",
        context={"immediate": True, "items": [{"title": title, "count": 1}]},
    )
    subject, text, html = outbox.render_parts(message)
    url = f"https://wassla.example{reverse(route)}{query}"
    assert subject == "Wassla: work needs you now"
    assert url in text
    assert f'href="{escape(url, quote=True)}"' in html
    assert "under Administration" in text


@override_settings(FRONTEND_BASE_URL="https://wassla.example")
def test_multi_queue_staff_alert_links_each_queue_and_overview():
    message = OutboundMessage(
        kind=OutboundMessage.Kind.STAFF_ALERT,
        context={
            "summary": True,
            "items": [
                {"title": "Paid parcels awaiting approval", "count": 2},
                {"title": "ID checks to review", "count": 1},
                {"title": "Tickets to review", "count": 3},
            ],
        },
    )
    _, text, html = outbox.render_parts(message)
    for route, query in (
        ("admin_console:requests", "?status=pending_approval"),
        ("admin_console:kyc-queue", "?status=pending"),
        ("admin_console:proof-queue", "?status=pending"),
        ("admin_console:overview", ""),
    ):
        url = f"https://wassla.example{reverse(route)}{query}"
        assert url in text
        assert f'href="{escape(url, quote=True)}"' in html


@pytest.mark.parametrize("base", ["", "http://wassla.example", "https://[invalid"])
def test_staff_alert_withholds_links_without_https_base(base):
    message = OutboundMessage(
        kind=OutboundMessage.Kind.STAFF_ALERT,
        context={"items": [{"title": "ID checks to review", "count": 1},
                           {"title": "Tickets to review", "count": 2}]},
    )
    with override_settings(FRONTEND_BASE_URL=base):
        _, text, html = outbox.render_parts(message)
    assert "ID checks to review" in text
    assert "/admin/" not in text
    assert "/admin/" not in html


def test_staff_alert_render_rejects_unknown_queue():
    message = OutboundMessage(
        kind=OutboundMessage.Kind.STAFF_ALERT,
        context={"items": [{"title": "<script>unknown</script>", "count": 1}]},
    )
    with pytest.raises(outbox.SecretUnavailable):
        outbox.render_parts(message)


# --- direct delivery and fresh checks in the outbox --------------------------------


def queued_staff_alert(
    staff, *, key="direct:1", title="Open disputes", queued="immediate"
) -> OutboundMessage:
    items = [{"title": title, "count": 1, "waiting_since": ""}]
    if queued == "immediate":
        context = {"immediate": True, "summary": False, "items": items}
    else:
        context = {"summary": queued == "summary", "items": items}
    return outbox.enqueue_message(
        kind=OutboundMessage.Kind.STAFF_ALERT,
        key=key,
        to_email=staff.email,
        recipient_user_id=staff.pk,
        context=context,
    )


def test_queued_staff_alert_cancels_when_fresh_eligibility_is_gone():
    staff_removed = make_staff("removed@example.test", "super_admin")
    staff_email = make_staff("changed@example.test", "super_admin")
    staff_optout = make_staff("optout@example.test", "super_admin")
    previous_mode(staff_optout, StaffAlertSetting.Mode.OFF)
    staff_queue = make_staff("queue@example.test", "super_admin")
    previous_mode(staff_queue, StaffAlertSetting.Mode.IMMEDIATE_DAILY)
    messages = [
        (queued_staff_alert(staff_removed, key="fresh:staff"), staff_removed),
        (queued_staff_alert(staff_email, key="fresh:email"), staff_email),
        (queued_staff_alert(staff_optout, key="fresh:optout"), staff_optout),
        (
            queued_staff_alert(
                staff_queue, key="fresh:queue", title="ID checks to review"
            ),
            staff_queue,
        ),
    ]
    User.objects.filter(pk=staff_removed.pk).update(is_banned=True)
    User.objects.filter(pk=staff_email.pk).update(email="new-address@example.test")
    assign_admin_roles(staff_queue, [AdminRole.SUPPORT])
    # Chosen again after the role change, so only the queue is gone.
    StaffAlertSetting.objects.filter(user=staff_queue).update(
        mode=StaffAlertSetting.Mode.IMMEDIATE_DAILY
    )
    with (
        override_settings(TRANSACTIONAL_EMAIL_ENABLED=True),
        patch.object(outbox, "_send_email_via_provider") as send,
    ):
        for message, _staff in messages:
            assert outbox.dispatch_message(message_id=message.pk) == "cancelled"
    send.assert_not_called()
    assert [
        OutboundMessage.objects.get(pk=message.pk).last_error for message, _staff in messages
    ] == [
        "staff_alert_recipient_inactive",
        "staff_alert_email_changed",
        "staff_alert_opted_out",
        "staff_alert_queue_hidden",
    ]
    assert not OutboundMessage.objects.exclude(status=OutboundMessage.Status.CANCELLED).exists()


def test_queued_staff_alert_cancels_when_staff_authority_is_revoked():
    roles_removed = make_staff("roles-removed@example.test", "finance")
    disabled = make_staff("disabled@example.test", "finance")
    messages = [
        (queued_staff_alert(roles_removed, key="revoked:roles"), roles_removed),
        (queued_staff_alert(disabled, key="revoked:disabled"), disabled),
    ]
    assign_admin_roles(roles_removed, [])
    User.objects.filter(pk=disabled.pk).update(is_active=False)
    with (
        override_settings(TRANSACTIONAL_EMAIL_ENABLED=True),
        patch.object(outbox, "_send_email_via_provider") as send,
    ):
        for message, _staff in messages:
            assert outbox.dispatch_message(message_id=message.pk) == "cancelled"
    send.assert_not_called()
    assert [
        OutboundMessage.objects.get(pk=message.pk).last_error for message, _staff in messages
    ] == ["staff_alert_recipient_inactive", "staff_alert_recipient_inactive"]
    assert not OutboundMessage.objects.exclude(status=OutboundMessage.Status.CANCELLED).exists()


@pytest.mark.parametrize(
    ("queued", "mode", "result", "refusal"),
    [
        ("immediate", StaffAlertSetting.Mode.IMMEDIATE_DAILY, "dispatched", ""),
        ("immediate", StaffAlertSetting.Mode.URGENT_DAILY, "cancelled", "staff_alert_mode_changed"),
        ("immediate", StaffAlertSetting.Mode.URGENT, "cancelled", "staff_alert_mode_changed"),
        ("immediate", StaffAlertSetting.Mode.OFF, "cancelled", "staff_alert_opted_out"),
        ("summary", StaffAlertSetting.Mode.URGENT_DAILY, "dispatched", ""),
        ("summary", StaffAlertSetting.Mode.IMMEDIATE_DAILY, "dispatched", ""),
        ("summary", StaffAlertSetting.Mode.URGENT, "cancelled", "staff_alert_mode_changed"),
        ("summary", StaffAlertSetting.Mode.OFF, "cancelled", "staff_alert_opted_out"),
        ("urgent", StaffAlertSetting.Mode.URGENT, "dispatched", ""),
        ("urgent", StaffAlertSetting.Mode.URGENT_DAILY, "dispatched", ""),
        ("urgent", StaffAlertSetting.Mode.IMMEDIATE_DAILY, "cancelled", "staff_alert_mode_changed"),
        ("urgent", StaffAlertSetting.Mode.OFF, "cancelled", "staff_alert_opted_out"),
    ],
)
def test_queued_staff_alert_is_sent_only_in_a_mode_that_still_allows_it(
    queued, mode, result, refusal
):
    staff = make_staff(f"{queued}.{mode.value}@example.test", "super_admin")
    previous_mode(staff, mode)
    message = queued_staff_alert(staff, key=f"mode:{queued}:{mode.value}", queued=queued)
    with (
        override_settings(TRANSACTIONAL_EMAIL_ENABLED=True),
        patch.object(outbox, "_send_email_via_provider") as send,
    ):
        assert outbox.dispatch_message(message_id=message.pk) == result
    message.refresh_from_db()
    if result == "dispatched":
        send.assert_called_once()
        assert message.status == OutboundMessage.Status.DISPATCHED
        assert message.last_error == ""
    else:
        send.assert_not_called()
        assert message.status == OutboundMessage.Status.CANCELLED
        assert message.last_error == refusal


@pytest.mark.parametrize(
    "context",
    [
        {},
        {"summary": True, "items": "not-a-list"},
        {"summary": True, "items": []},
        {"summary": True, "items": ["not-a-dict"]},
        {"summary": True, "items": [{}]},
        {"summary": True, "items": [{"title": ["unhashable"]}]},
        {"summary": True, "items": [{"title": ""}]},
        {"summary": True, "items": [{"title": "Open disputes"}, {"title": 7}]},
    ],
)
def test_queued_staff_alert_with_a_malformed_item_fails_closed(context):
    staff = make_staff("malformed-context@example.test", "super_admin")
    previous_mode(staff, StaffAlertSetting.Mode.URGENT_DAILY)
    message = outbox.enqueue_message(
        kind=OutboundMessage.Kind.STAFF_ALERT,
        key="malformed:1",
        to_email=staff.email,
        recipient_user_id=staff.pk,
        context=context,
    )
    with (
        override_settings(TRANSACTIONAL_EMAIL_ENABLED=True),
        patch.object(outbox, "_send_email_via_provider") as send,
    ):
        assert outbox.dispatch_message(message_id=message.pk) == "cancelled"
    send.assert_not_called()
    message.refresh_from_db()
    assert message.status == OutboundMessage.Status.CANCELLED
    assert message.last_error == "staff_alert_unknown_queue"


def test_direct_staff_email_waits_for_activation_review():
    staff = make_staff("hold@example.test", "super_admin")
    message = queued_staff_alert(staff, key="hold:1")
    cutoff = timezone.now() + timedelta(minutes=1)
    with (
        override_settings(
            TRANSACTIONAL_EMAIL_ENABLED=True, EMAIL_ACTIVATION_NOT_BEFORE=cutoff
        ),
        patch.object(outbox, "_send_email_via_provider") as send,
    ):
        assert outbox.dispatch_message(message_id=message.pk) == "activation_held"
    send.assert_not_called()
    message.refresh_from_db()
    assert message.status == OutboundMessage.Status.PENDING
    assert message.attempts == 0
    assert message.last_error == ""
    OutboundMessage.objects.filter(pk=message.pk).update(
        activation_reviewed_at=timezone.now()
    )
    with (
        override_settings(
            TRANSACTIONAL_EMAIL_ENABLED=True, EMAIL_ACTIVATION_NOT_BEFORE=cutoff
        ),
        patch.object(outbox, "_send_email_via_provider") as send,
    ):
        assert outbox.dispatch_message(message_id=message.pk) == "dispatched"
    send.assert_called_once()


def test_direct_staff_email_keeps_the_obligation_when_rate_limited():
    staff = make_staff("rate@example.test", "super_admin")
    spent = OutboundMessage.objects.create(
        kind=OutboundMessage.Kind.KYC_STATUS,
        key="rate:accepted",
        to_email="member@example.test",
        status=OutboundMessage.Status.DISPATCHED,
        dispatched_at=timezone.now(),
    )
    message = queued_staff_alert(staff, key="rate:1")
    with (
        override_settings(
            TRANSACTIONAL_EMAIL_ENABLED=True, EMAIL_RATE_LIMIT_PER_MINUTE=1
        ),
        patch.object(outbox, "_send_email_via_provider") as send,
    ):
        assert outbox.dispatch_message(message_id=message.pk) == "rate_limited"
    send.assert_not_called()
    message.refresh_from_db()
    assert message.status == OutboundMessage.Status.PENDING
    assert message.attempts == 0
    OutboundMessage.objects.filter(pk=spent.pk).update(
        dispatched_at=timezone.now() - timedelta(minutes=2)
    )
    with (
        override_settings(
            TRANSACTIONAL_EMAIL_ENABLED=True, EMAIL_RATE_LIMIT_PER_MINUTE=1
        ),
        patch.object(outbox, "_send_email_via_provider") as send,
    ):
        assert outbox.dispatch_message(message_id=message.pk) == "dispatched"
    send.assert_called_once()


def test_staff_alert_outage_retries_with_backoff_and_reevaluates_on_retry():
    staff = make_staff("outage@example.test", "super_admin")
    message = queued_staff_alert(staff, key="outage:1")
    with (
        override_settings(TRANSACTIONAL_EMAIL_ENABLED=True),
        patch.object(
            outbox, "_send_email_via_provider", side_effect=OSError("provider down")
        ),
    ):
        with pytest.raises(outbox.EmailDeliveryError, match="provider_transient"):
            outbox.dispatch_message(message_id=message.pk)
    message.refresh_from_db()
    assert message.status == OutboundMessage.Status.PENDING
    assert message.attempts == 1
    assert message.last_error == "provider_transient"
    assert message.next_attempt_at is not None

    with (
        override_settings(TRANSACTIONAL_EMAIL_ENABLED=True),
        patch.object(outbox, "_send_email_via_provider") as send,
    ):
        assert outbox.dispatch_message(message_id=message.pk) == "retry_wait"
    send.assert_not_called()

    # The retry re-checks the fresh recipient: opted out meanwhile, cancelled.
    StaffAlertSetting.objects.update_or_create(
        user=staff, defaults={"mode": StaffAlertSetting.Mode.OFF}
    )
    OutboundMessage.objects.filter(pk=message.pk).update(next_attempt_at=timezone.now())
    with (
        override_settings(TRANSACTIONAL_EMAIL_ENABLED=True),
        patch.object(outbox, "_send_email_via_provider") as send,
    ):
        assert outbox.dispatch_message(message_id=message.pk) == "cancelled"
    send.assert_not_called()
    message.refresh_from_db()
    assert message.status == OutboundMessage.Status.CANCELLED
    assert message.last_error == "staff_alert_opted_out"


def test_staff_alert_retry_sends_once_after_a_transient_outage():
    staff = make_staff("retry@example.test", "super_admin")
    message = queued_staff_alert(staff, key="retry:1")
    with (
        override_settings(TRANSACTIONAL_EMAIL_ENABLED=True),
        patch.object(
            outbox, "_send_email_via_provider", side_effect=OSError("provider down")
        ),
    ):
        with pytest.raises(outbox.EmailDeliveryError):
            outbox.dispatch_message(message_id=message.pk)
    OutboundMessage.objects.filter(pk=message.pk).update(next_attempt_at=timezone.now())
    with (
        override_settings(TRANSACTIONAL_EMAIL_ENABLED=True),
        patch.object(outbox, "_send_email_via_provider") as send,
    ):
        assert outbox.dispatch_message(message_id=message.pk) == "dispatched"
    send.assert_called_once()
    message.refresh_from_db()
    assert message.status == OutboundMessage.Status.DISPATCHED
    assert message.attempts == 2


@override_settings(
    STORAGES={
        "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
        "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
    }
)
def test_the_console_saves_the_admins_own_choice():
    staff = make_staff()
    client = Client()
    staff_login(client, staff)
    page = client.get(reverse("admin_console:overview"))
    assert b'id="st-work-emails"' in page.content
    assert page.context["alert_mode"] == StaffAlertSetting.Mode.IMMEDIATE_DAILY
    url = reverse("admin_console:staff-alerts")
    assert client.post(url, {"mode": "urgent"}).status_code == 302
    assert StaffAlertSetting.objects.get(user=staff).mode == "urgent"
    client.post(url, {"mode": "everything"})
    assert StaffAlertSetting.objects.get(user=staff).mode == "urgent"
    assert client.get(url).status_code == 302


def test_one_failing_staff_member_does_not_stop_the_others_or_send_duplicates(caplog):
    import logging

    first_user = make_staff("first-fail@example.test", "super_admin")
    second_user = make_staff("second-ok@example.test", "super_admin")
    order = [u.pk for u in staff_alerts.users_with_admin_permission("view_dashboard")]
    failing_id = order[0]
    other_id = second_user.pk if failing_id == first_user.pk else first_user.pk
    failing_email = first_user.email if failing_id == first_user.pk else second_user.email
    state = {"fail": True}

    def cases(admin, **_):
        if state["fail"] and admin.pk == failing_id:
            raise RuntimeError(f"private detail {failing_email}")
        return {"disputes": [("1", None)]}

    with (
        patch.object(worklist, "alert_cases", side_effect=cases),
        caplog.at_level(logging.WARNING, logger="apps.admin_panel.staff_alerts"),
    ):
        with pytest.raises(RuntimeError):
            staff_alerts.run_due(MORNING)

    assert [m.recipient_user_id for m in alerts()] == [other_id]
    failing_setting = StaffAlertSetting.objects.get(user_id=failing_id)
    assert failing_setting.notified == {}
    assert failing_setting.last_checked_at is None
    logged = " ".join(record.getMessage() for record in caplog.records)
    assert str(failing_id) in logged
    assert failing_email not in logged
    assert "private detail" not in logged

    state["fail"] = False
    with patch.object(worklist, "alert_cases", side_effect=cases):
        assert staff_alerts.run_due(MORNING + timedelta(seconds=5)) == 1
    assert sorted(m.recipient_user_id for m in alerts()) == sorted([failing_id, other_id])


def test_a_role_change_moves_work_emails_still_on_the_old_default():
    modes = StaffAlertSetting.Mode
    for old, new, before, after in (
        ("support", "super_admin", modes.URGENT_DAILY, modes.IMMEDIATE_DAILY),
        ("super_admin", "support", modes.IMMEDIATE_DAILY, modes.URGENT_DAILY),
        ("support", "super_admin", modes.OFF, modes.OFF),
        ("super_admin", "support", modes.URGENT, modes.URGENT),
        ("support", "finance", modes.URGENT_DAILY, modes.URGENT_DAILY),
    ):
        user = make_staff(f"{old}-{new}-{before}@example.test", role=old)
        previous_mode(user, before)
        assign_admin_roles(user, [new])
        assert StaffAlertSetting.objects.get(user=user).mode == after, (old, new, before)
