"""Staff console Payouts tab for Stripe Connect accounts inside Wassla."""

from __future__ import annotations

import html as html_lib
import unittest
from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from unittest.mock import patch

import pytest
from django.core.exceptions import PermissionDenied, ValidationError
from django.db import connection, connections
from django.test import TransactionTestCase, override_settings
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone

from apps.core.middleware import ZONE
from apps.core.templatetags.console import when

from apps.admin_panel.console_payout_account import (
    REMINDER_ACTION,
    send_payout_reminder,
    stripe_state_summary,
    traveler_reply_messages,
)
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.services import record_admin_action
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core import channels
from apps.core.redis_bus import publish_after_commit
from apps.finance import payout_accounts
from apps.finance import payout_requirements as req_guide
from apps.finance.models import (
    FinanceHold,
    PayoutProviderOperation,
    ScheduledJob,
    StripePayoutAccount,
    TravelerPayoutMethod,
)
from apps.finance.payout_accounts import (
    Readiness,
    evaluate_readiness,
    mask_account,
)
from apps.finance.payout_profiles import set_preference
from apps.finance.tests.factories import make_user
from apps.finance.tests.test_f1_setup_freeze import in_own_connection
from apps.finance.tests.test_phase8fh2_accounts import (
    H2,
    bind_version,
    make_account,
)
from apps.finance.tests.test_phase8fh3_concurrency import (
    _seed_admin_roles,
    _seed_settings,
)
from apps.notifications import transport
from apps.notifications.models import Notification, OutboundMessage

pytestmark = pytest.mark.django_db

STATIC_TEST = {
    "STORAGES": {
        "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
        "staticfiles": {
            "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
        },
    }
}

OLD_CONTROLLER = {
    "stripe_dashboard.type": "express",
    "requirement_collection": "stripe",
    "fees.payer": "application",
    "losses.payments": "application",
    "is_controller": True,
}


def _staff(email: str, role: str = "finance"):
    user = make_user(email, is_staff=True)
    assign_admin_roles(user, [role])
    return user


def _traveler(email: str = "staff-tab-traveler@example.com", *, lang: str = "en"):
    user = make_user(email, is_email_verified=True)
    user.full_name = "Amine Haddad"
    user.preferred_language = lang
    user.save(update_fields=["full_name", "preferred_language"])
    set_preference(
        actor=user, currency="EUR", enabled=True, country="FR", expected_revision=0
    )
    return user


def _tab(client, user, **query):
    url = reverse("admin_console:user-detail", args=(user.pk,))
    params = {"tab": "payouts", **query}
    return client.get(url, params)


def _remind_url(account):
    return reverse("admin_console:payout-account-remind", args=(account.pk,))


@pytest.fixture
def configured():
    with override_settings(**H2, **STATIC_TEST):
        yield


def test_state_sentences_cover_every_state(configured, client):
    staff = _staff("states-finance@example.com")
    staff_login(client, staff)

    cases = [
        (
            "ready",
            {},
            "Can be paid",
            False,
        ),
        (
            "paused",
            {
                "payouts_enabled": False,
                "disabled_reason": "requirements.past_due",
                "past_due_codes": ["individual.verification.document"],
                "requirement_errors": [
                    {
                        "requirement": "individual.verification.document",
                        "code": "verification_document_blurry",
                    }
                ],
                "requirements_deadline": timezone.now() - timedelta(days=1),
            },
            "Stripe needs information. Payouts are paused.",
            True,
        ),
        (
            "pending_payouts_enabled",
            {
                "payouts_enabled": True,
                "pending_verification_codes": ["individual.verification.document"],
            },
            "Can be paid",
            False,
        ),
        (
            "checking",
            {
                "payouts_enabled": False,
                "pending_verification_codes": ["individual.verification.document"],
            },
            "Stripe is checking the details",
            False,
        ),
        (
            "setup",
            {
                "details_submitted": False,
                "setup_completed_at": None,
                "transfers_status": "unrequested",
                "payouts_enabled": False,
                "eur_bank_present": False,
                "external_account_id": "",
                "requirement_codes": ["individual.verification.document"],
                "requirements_deadline": timezone.now() + timedelta(days=5),
            },
            "Setup not finished",
            False,
        ),
        (
            "first_submission_missing",
            {
                "details_submitted": True,
                "setup_completed_at": None,
                "payouts_enabled": False,
                "requirement_codes": ["individual.verification.document"],
                "requirement_errors": [
                    {
                        "requirement": "individual.verification.document",
                        "code": "verification_document_blurry",
                    }
                ],
                "requirements_deadline": timezone.now() + timedelta(days=5),
            },
            "Setup not finished",
            True,
        ),
        (
            "old",
            {"controller_summary": OLD_CONTROLLER},
            "Old kind of account: retire it so the traveler can set up again",
            False,
        ),
    ]
    for name, overrides, expected_sentence, expect_missing in cases:
        traveler = _traveler(f"state-{name}@example.com")
        account = make_account(
            traveler,
            provider_account_id=f"acct_1TEST{name}0001",
            **overrides,
        )
        bind_version(traveler, account)
        response = _tab(client, traveler)
        assert response.status_code == 200, name
        body = response.content.decode()
        assert expected_sentence in body, name
        assert mask_account(account.provider_account_id) in body, name
        assert account.provider_account_id not in body, name
        if expect_missing:
            assert "What is missing" in body
            assert "Your ID document" in body
            assert "Not clear enough to read" in body
            assert "What to tell the traveler" in body
            assert "Send the reminder again" in body
            if name == "first_submission_missing":
                assert "Stripe needs information. Payouts are paused." not in body
        else:
            assert "What is missing" not in body
            assert "Send the reminder again" not in body
        if name == "old":
            assert reverse("admin_console:payout-account-retire", args=(account.pk,)) in body
            assert "What to tell the traveler" not in body


def test_ready_verdict_with_due_items_shows_can_be_paid_and_missing_items(
    configured, client
):
    """Matches the readiness rule where due items before deadline do not pause payouts."""

    traveler = _traveler("pre-deadline@example.com")
    deadline = timezone.now() + timedelta(days=10)
    account = make_account(
        traveler,
        requirement_codes=["individual.verification.document"],
        requirements_deadline=deadline,
    )
    bind_version(traveler, account)
    staff_login(client, _staff("pre-deadline-fin@example.com"))

    response = _tab(client, traveler)
    body = response.content.decode()
    assert "Can be paid" in body
    assert "Stripe needs information. Payouts are paused." not in body
    assert "France" in body
    assert "What is missing" in body
    assert "Until when" in body
    assert "Due before" not in body
    with timezone.override(ZONE):
        expected_deadline = when(deadline)
    assert body.count(expected_deadline) == 1
    assert "What to tell the traveler" in body
    assert "Send the reminder again" in body


def test_hold_and_disabled_state_sentences():
    assert (
        stripe_state_summary(
            Readiness("needs_attention", "compliance_hold", False), paused=True
        )["label"]
        == "Payouts are on hold at Wassla."
    )
    assert (
        stripe_state_summary(
            Readiness("needs_attention", "account_disabled", False), paused=False
        )["label"]
        == "Stripe stopped payouts on this account."
    )


def test_ready_with_hold_on_tab_shows_hold_without_raw_codes(configured, client):
    traveler = _traveler("hold-traveler@example.com")
    account = make_account(traveler)
    bind_version(traveler, account)
    FinanceHold.objects.create(
        account=account,
        kind="compliance",
        reason_code="compliance_review",
        source_reference="hold-tab-test-1",
    )
    staff_login(client, _staff("hold-reader@example.com"))
    body = _tab(client, traveler).content.decode()
    assert "Payouts are on hold at Wassla." in body
    assert "Active hold" in body


@pytest.mark.parametrize("lang", ["en", "fr", "ar"])
def test_ready_message_covers_every_item_code_and_language_safely(configured, lang):
    app_paths = {
        "en": "Profile → How you get paid",
        "fr": "Profil → Comment on vous paie",
        "ar": "الحساب ← كيف تستلم أموالك",
    }
    safety_markers = {
        "en": "do not send documents",
        "fr": "ne jamais envoyer de documents",
        "ar": "عدم إرسال الوثائق",
    }
    raw_by_item = {
        "name": "individual.first_name",
        "birth_date": "individual.dob.day",
        "address": "individual.address.line1",
        "phone": "individual.phone",
        "email": "individual.email",
        "id_number": "individual.id_number",
        "id_document": "individual.verification.document",
        "address_document": "individual.verification.additional_document",
        "selfie_check": "individual.verification.liveness",
        "bank_account": "external_account",
        "agreement": "tos_acceptance.date",
        "business_details": "business_profile.mcc",
        "other": "totally.unknown.stripe_field",
    }
    assert set(raw_by_item) == set(req_guide.ITEM_CODES)
    error_by_problem = {
        "unreadable": "verification_document_blurry",
        "expired": "verification_document_expired",
        "does_not_match": "verification_document_name_mismatch",
        "missing": "verification_document_missing",
        "not_accepted": "verification_document_not_supported",
        "other": "mystery_error_code_xyz",
    }
    assert set(error_by_problem) == set(req_guide.PROBLEM_CODES)

    traveler = _traveler(f"reply-{lang}@example.com", lang=lang)
    deadline = timezone.now() + timedelta(days=12)
    account = make_account(
        traveler,
        provider_account_id="acct_1TESTSECRET9999",
        external_account_id="ba_1TESTBANK7788",
        requirement_codes=list(raw_by_item.values()),
        requirement_errors=[
            {"requirement": raw_by_item[item], "code": error_by_problem[prob]}
            for item, prob in zip(
                req_guide.ITEM_CODES,
                list(req_guide.PROBLEM_CODES) * 3,
                strict=False,
            )
        ],
        requirements_deadline=deadline,
    )
    replies = traveler_reply_messages(account, preferred_language=lang)
    assert [r["lang"] for r in replies][0] == lang
    assert replies[0]["open"] is True
    assert all(r["open"] is False for r in replies[1:])
    chosen = replies[0]
    assert chosen["dir"] == ("rtl" if lang == "ar" else "ltr")
    text = chosen["text"]
    assert app_paths[lang] in text
    assert safety_markers[lang] in text
    assert "partner" not in text.lower()
    for code in req_guide.ITEM_CODES:
        assert req_guide.ITEM_LABELS[lang][code] in text, (lang, code)
    for prob in req_guide.PROBLEM_CODES:
        expected = req_guide.PROBLEM_LABELS[lang][prob]
        assert (expected if lang == "ar" else expected.lower()) in text, (lang, prob)
    for raw in (*raw_by_item.values(), *error_by_problem.values(), "acct_", "ba_", "7788"):
        assert raw not in text


def test_ready_message_paused_with_no_mapped_items(configured):
    traveler = _traveler("paused-empty@example.com")
    account = make_account(
        traveler,
        payouts_enabled=False,
        disabled_reason="requirements.past_due",
        past_due_codes=[],
        requirement_codes=[],
    )
    replies = traveler_reply_messages(account, preferred_language="en")
    assert len(replies) == 3
    assert "paused" in replies[0]["text"].lower()
    assert "Profile → How you get paid" in replies[0]["text"]
    assert "do not send documents" in replies[0]["text"]


def test_copy_button_carries_exact_message_and_no_raw_data_on_page(configured, client):
    traveler = _traveler("privacy-tab@example.com", lang="fr")
    account = make_account(
        traveler,
        provider_account_id="acct_1TESTPRIVACY8821",
        external_account_id="ba_1TESTBANK9944",
        last_bank_account_id="ba_1TESTBANK9944",
        requirement_codes=["individual.verification.document"],
        requirement_errors=[
            {
                "requirement": "individual.verification.document",
                "code": "verification_document_expired",
            }
        ],
        setup_completed_at=timezone.now() - timedelta(days=2),
        requirements_deadline=timezone.now() + timedelta(days=5),
    )
    bind_version(traveler, account)
    method = TravelerPayoutMethod.objects.get(traveler=traveler, currency="EUR")
    op = PayoutProviderOperation.objects.create(
        method=method,
        kind="account_create",
        account_scope=account.platform_id,
        provider_mode="test",
        sequence=1,
        idempotency_key=account.creation_operation_key,
        request_fingerprint="fp-privacy",
        currency="EUR",
        status="succeeded",
    )
    # Earlier retired account agreement must NOT leak into this account's timeline.
    record_admin_action(
        actor=traveler,
        action="payout_account.agreement_accepted",
        target=method,
        after={"country": "DE", "mode": "test", "operation": "old-op-uuid-999"},
    )
    record_admin_action(
        actor=traveler,
        action="payout_account.agreement_accepted",
        target=method,
        after={"country": "FR", "mode": "test", "operation": str(op.public_reference)},
    )
    record_admin_action(
        actor=traveler,
        action="payout_account.bound",
        target=account,
        after={"country": "FR", "mode": "test", "operation": str(op.public_reference)},
    )
    record_admin_action(
        actor=traveler,
        action="payout_account.change_confirmed",
        target=account,
        after={"mode": "test"},
    )
    record_admin_action(
        actor=traveler,
        action="payout_account.bank_changed",
        target=account,
        before={"bank_id": "ba_1TE…1234"},
        after={"bank_id": "ba_1TE…9944", "mode": "test"},
    )
    payout_accounts._notify_requirements_stage(
        account,
        stage="requested",
        episode=1,
        req_key="abcdef0123456789abcdef",
        deadline=account.requirements_deadline,
    )
    staff_login(client, _staff("privacy-fin@example.com"))
    response = _tab(client, traveler)
    raw_html = response.content.decode()
    decoded = html_lib.unescape(raw_html)

    assert "data-copy=" in raw_html
    assert "Profil → Comment on vous paie" in decoded
    assert "Stripe agreement accepted" in raw_html
    assert "Account opened" in raw_html
    assert "Opened for France" in raw_html
    assert "Opened for FR" not in raw_html
    assert "Setup finished" in raw_html
    assert "Email code confirmed" in raw_html
    assert "Bank account changed" in raw_html
    assert "Message sent: information needed" in raw_html
    assert "In-app, push and email" in raw_html
    assert mask_account(account.provider_account_id) in raw_html

    for forbidden in (
        "acct_1TESTPRIVACY8821",
        "ba_1TESTBANK9944",
        "ba_1TE…1234",
        "ba_1TE…9944",
        "9944",
        "1234",
        "individual.verification.document",
        "verification_document_expired",
        str(op.public_reference),
        str(account.public_reference),
        "old-op-uuid-999",
    ):
        assert forbidden not in raw_html, forbidden


def test_resend_requirements_notice_reaches_push_in_app_and_email_once(configured):
    traveler = _traveler("resend-once@example.com")
    deadline = timezone.now() + timedelta(days=7)
    account = make_account(
        traveler,
        requirement_codes=["individual.verification.document"],
        requirements_deadline=deadline,
        requirements_notice_state={"episode": 1, "stages": ["requested"]},
    )
    # Earlier automatic notice already exists.
    payout_accounts._notify_requirements_stage(
        account,
        stage="requested",
        episode=1,
        req_key="0123456789abcdef0123",
        deadline=deadline,
    )
    assert Notification.objects.filter(recipient=traveler).count() == 1
    assert OutboundMessage.objects.filter(recipient_user=traveler).count() == 1

    now = timezone.now()
    fcm_calls = []
    with patch(
        "apps.notifications.push.enqueue_fcm_for_event",
        side_effect=lambda **kw: fcm_calls.append(kw),
    ), patch("apps.core.redis_bus.get_client") as mock_redis:
        mock_redis.return_value.publish.return_value = 1
        stage1 = req_guide.resend_requirements_notice(account, now=now)
        stage2 = req_guide.resend_requirements_notice(account, now=now)
        for job in ScheduledJob.objects.filter(kind="notification_dispatch", status="pending"):
            transport.dispatch_event(job.payload)

    assert stage1 == stage2 == "requested"
    # Automatic notice + ONE resent notice (never duplicated for the same `now`).
    assert Notification.objects.filter(recipient=traveler).count() == 2
    assert OutboundMessage.objects.filter(recipient_user=traveler).count() == 2
    resend_notif = Notification.objects.filter(recipient=traveler).order_by("-pk").first()
    assert resend_notif.payload["event"] == "requirements_needed"
    assert any(
        call["event_id"] == resend_notif.event_id and call["targets"] == [traveler.pk]
        for call in fcm_calls
    )
    assert (
        sum(1 for call in fcm_calls if call["event_id"] == resend_notif.event_id) == 1
    )

    # Paused account emits `payouts_paused`.
    paused_account = make_account(
        _traveler("resend-paused@example.com"),
        provider_account_id="acct_1TESTRESENDPAUSE",
        payouts_enabled=False,
        disabled_reason="requirements.past_due",
        past_due_codes=["individual.verification.document"],
    )
    assert req_guide.resend_requirements_notice(paused_account, now=now) == "paused"
    assert (
        Notification.objects.get(recipient=paused_account.traveler).payload["event"]
        == "payouts_paused"
    )

    # Clean account with nothing missing refuses.
    clean_account = make_account(
        _traveler("resend-clean@example.com"),
        provider_account_id="acct_1TESTRESENDCLEAN",
    )
    with pytest.raises(ValueError):
        req_guide.resend_requirements_notice(clean_account, now=now)


def test_remind_permissions_reason_audit_mode_and_hourly_limit(configured, client):
    traveler = _traveler("remind-flow@example.com")
    account = make_account(
        traveler,
        requirement_codes=["individual.verification.document"],
        requirements_deadline=timezone.now() + timedelta(days=5),
    )
    bind_version(traveler, account)

    # Unauthorized roles get 403 and no side effects.
    for role in ("ops", "support", "trust_verification"):
        actor = _staff(f"remind-{role}@example.com", role)
        staff_login(client, actor)
        assert client.post(_remind_url(account), {"reason": "Check app"}).status_code == 403
        with pytest.raises(PermissionDenied):
            send_payout_reminder(actor=actor, account_id=account.pk, reason="Check app")

    # retry_payouts alone (without view_payouts) is still refused.
    partial = make_user("partial-retry@example.com", is_staff=True)
    from django.contrib.auth.models import Permission

    partial.user_permissions.add(
        Permission.objects.get(
            content_type__app_label="admin_panel", codename="retry_payouts"
        )
    )
    with pytest.raises(PermissionDenied):
        send_payout_reminder(actor=partial, account_id=account.pk, reason="Check app")

    # Finance in read-only mode query is refused (403) and controls are hidden.
    finance = _staff("remind-finance@example.com", "finance")
    staff_login(client, finance)
    read_only = _tab(client, traveler, mode="live")
    assert "Send the reminder again" not in read_only.content.decode()
    assert (
        client.post(
            _remind_url(account) + "?mode=live", {"reason": "Wrong mode"}
        ).status_code
        == 403
    )

    # Empty / whitespace / too-long reasons are rejected with no side effects.
    for bad_reason in ("", "   ", "x" * 501):
        resp = client.post(_remind_url(account), {"reason": bad_reason})
        assert resp.status_code == 302
        assert not AdminAuditLog.objects.filter(action=REMINDER_ACTION).exists()
        assert not Notification.objects.filter(recipient=traveler).exists()

    # Valid reminder sends once and writes a complete audit row.
    resp = client.post(_remind_url(account), {"reason": "Traveler asked for help."})
    assert resp.status_code == 302
    log = AdminAuditLog.objects.get(action=REMINDER_ACTION)
    assert log.actor_id == finance.pk
    assert log.target_type == "finance.stripepayoutaccount"
    assert log.target_id == str(account.pk)
    assert log.reason == "Traveler asked for help."
    assert log.before == {
        "last_reminder_at": None,
        "payouts_paused": False,
        "missing_items": ["id_document"],
    }
    assert log.after["stage"] == "requested"
    assert log.after["missing_items"] == ["id_document"]
    assert log.after["mode"] == "test"
    assert Notification.objects.filter(recipient=traveler).count() == 1
    assert OutboundMessage.objects.filter(recipient_user=traveler).count() == 1

    # Within an hour: UI shows cooldown and server refuses a second send.
    page_after = _tab(client, traveler).content.decode()
    assert "Last reminder sent" in page_after
    assert _remind_url(account) not in page_after
    with pytest.raises(ValidationError) as exc:
        send_payout_reminder(
            actor=finance,
            account_id=account.pk,
            reason="Too soon",
            now=log.created_at + timedelta(minutes=59, seconds=59),
        )
    assert exc.value.code == "reminder_rate_limited"
    assert AdminAuditLog.objects.filter(action=REMINDER_ACTION).count() == 1

    # After an hour: allowed again, reading the last reminder in one query.
    with CaptureQueriesContext(connection) as queries:
        second_log = send_payout_reminder(
            actor=finance,
            account_id=account.pk,
            reason="Still missing after an hour",
            now=log.created_at + timedelta(hours=1, seconds=1),
        )
    reminder_lookups = [
        q["sql"]
        for q in queries
        if "SELECT" in q["sql"]
        and AdminAuditLog._meta.db_table in q["sql"]
        and REMINDER_ACTION in q["sql"]
    ]
    assert len(reminder_lookups) == 1
    assert second_log.before["last_reminder_at"] == log.created_at.isoformat()
    assert AdminAuditLog.objects.filter(action=REMINDER_ACTION).count() == 2
    assert Notification.objects.filter(recipient=traveler).count() == 2
    assert OutboundMessage.objects.filter(recipient_user=traveler).count() == 2

    # Unsubmitted initial setup is refused even with raw requirement codes.
    unsubmitted = make_account(
        _traveler("remind-unsubmitted@example.com"),
        provider_account_id="acct_1TESTREMINDUNSUB",
        details_submitted=False,
        setup_completed_at=None,
        payouts_enabled=False,
        requirement_codes=["individual.verification.document"],
    )
    with pytest.raises(ValidationError) as exc_unsub:
        send_payout_reminder(actor=finance, account_id=unsubmitted.pk, reason="Test")
    assert exc_unsub.value.code == "nothing_missing"

    # Clean, old-kind, and retired accounts are refused.
    clean = make_account(
        _traveler("remind-clean@example.com"),
        provider_account_id="acct_1TESTREMINDCLN",
    )
    with pytest.raises(ValidationError) as exc_clean:
        send_payout_reminder(actor=finance, account_id=clean.pk, reason="Test")
    assert exc_clean.value.code == "nothing_missing"

    old = make_account(
        _traveler("remind-old@example.com"),
        provider_account_id="acct_1TESTREMINDOLD",
        controller_summary=OLD_CONTROLLER,
    )
    with pytest.raises(ValidationError) as exc_old:
        send_payout_reminder(actor=finance, account_id=old.pk, reason="Test")
    assert exc_old.value.code == "old_kind_account"

    StripePayoutAccount.objects.filter(pk=account.pk).update(active=False)
    with pytest.raises(ValidationError) as exc_inactive:
        send_payout_reminder(
            actor=finance,
            account_id=account.pk,
            reason="Test",
            now=log.created_at + timedelta(hours=3),
        )
    assert exc_inactive.value.code == "account_inactive"


def test_super_admin_can_send_reminder(configured, client):
    traveler = _traveler("remind-super@example.com")
    account = make_account(
        traveler,
        requirement_codes=["external_account"],
    )
    bind_version(traveler, account)
    staff_login(client, _staff("super-remind@example.com", "super_admin"))
    resp = client.post(_remind_url(account), {"reason": "Support follow-up."})
    assert resp.status_code == 302
    assert AdminAuditLog.objects.filter(action=REMINDER_ACTION).count() == 1


def test_timeline_keeps_in_app_only_label_when_no_email_exists(configured, client):
    traveler = _traveler("no-email-label@example.com")
    account = make_account(traveler)
    bind_version(traveler, account)
    publish_after_commit(
        channels.PAYOUT_STATUS_CHANGED,
        {
            "event": "bank_changed",
            "message_key": "payout.bank_changed",
            "currency": "EUR",
        },
        targets=[traveler.pk],
        idempotency_key=f"manual-test-{account.pk}",
    )
    staff_login(client, _staff("no-email-fin@example.com"))
    body = _tab(client, traveler).content.decode()
    assert "Message sent: bank account changed" in body
    assert "In-app and push" in body


def test_evaluate_readiness_matches_payouts_paused_for_past_due(configured):
    traveler = _traveler("past-due-check@example.com")
    account = make_account(
        traveler,
        payouts_enabled=False,
        disabled_reason="requirements.past_due",
        past_due_codes=["individual.verification.document"],
    )
    verdict = evaluate_readiness(account)
    assert verdict.ready is False
    assert req_guide.payouts_paused_for_requirements(account) is True


@unittest.skipUnless(
    connection.vendor == "postgresql", "Row locks are PostgreSQL's."
)
@override_settings(**H2)
class ConcurrentReminderTests(TransactionTestCase):
    """Two simultaneous reminder clicks send only one notification and one audit row."""

    def setUp(self):
        publisher = patch("apps.notifications.transport.dispatch_promptly")
        publisher.start()
        self.addCleanup(publisher.stop)
        _seed_settings()
        _seed_admin_roles()
        self.finance = _staff("race-fin@example.com", "finance")
        self.traveler = _traveler("race-traveler@example.com")
        self.account = make_account(
            self.traveler,
            requirement_codes=["individual.verification.document"],
            requirements_deadline=timezone.now() + timedelta(days=3),
        )
        bind_version(self.traveler, self.account)

    def test_two_simultaneous_reminders_send_exactly_once(self):
        fixed_now = timezone.now()

        def attempt():
            try:
                send_payout_reminder(
                    actor=self.finance,
                    account_id=self.account.pk,
                    reason="Concurrent click test",
                    now=fixed_now,
                )
                return "sent"
            except ValidationError as exc:
                return exc.code

        with ThreadPoolExecutor(max_workers=2) as pool:
            f1 = pool.submit(in_own_connection(attempt))
            f2 = pool.submit(in_own_connection(attempt))
            results = sorted([f1.result(30), f2.result(30)])
        connections.close_all()

        assert results == ["reminder_rate_limited", "sent"]
        assert AdminAuditLog.objects.filter(action=REMINDER_ACTION).count() == 1
        assert Notification.objects.filter(recipient=self.traveler).count() == 1
        assert OutboundMessage.objects.filter(recipient_user=self.traveler).count() == 1
