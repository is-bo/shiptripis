"""Tests for Wassla Support emails, reminders, unread email and auto-solve."""

from __future__ import annotations

import json
from datetime import datetime, timedelta
from html import escape
from unittest.mock import patch

import pytest
from django.core.cache import cache
from django.test import TestCase, override_settings
from django.utils import timezone

from apps.accounts.models import User
from apps.admin_panel import worklist
from apps.admin_panel.models import StaffAlertSetting
from apps.admin_panel.permissions import assign_admin_roles
from apps.core.locale_format import format_utc_datetime
from apps.core.tests.business_settings_seed import seed_business_settings
from apps.finance.models import ScheduledJob
from apps.notifications import outbox
from apps.notifications.models import OutboundMessage
from apps.support import follow_ups, hours, services
from apps.support.models import SupportMessage, SupportThread

from .world import (
    draft,
    make_deal,
    make_member,
    make_staff,
    patch_chat_url,
    seed_support_roles,
)

pytestmark = pytest.mark.usefixtures("simulated_stripe")


def _waiting_emails():
    return OutboundMessage.objects.filter(kind=OutboundMessage.Kind.SUPPORT_WAITING).order_by("pk")


def _answer_emails():
    return OutboundMessage.objects.filter(kind=OutboundMessage.Kind.SUPPORT_ANSWER).order_by("pk")


class SupportEmailsTestBase(TestCase):
    def setUp(self):
        super().setUp()
        cache.clear()
        seed_business_settings()
        seed_support_roles()
        self.member = make_member("amina", full_name="Amina Secretname")
        self.support = make_staff("support", "sup", full_name="Lina Staffname")
        self.trust = make_staff("trust_verification", "tru", full_name="Omar Staffname")
        self.super_admin = make_staff("super_admin", "adm", full_name="Sara Staffname")
        self.ops = make_staff("ops", "ops")
        self.finance = make_staff("finance", "fin")


class SupportWaitingEmailTests(SupportEmailsTestBase):
    def test_recipients_assignee_lost_role_off_and_own_case(self):
        services.send_from_member(self.member, draft("Hello team"))
        self.assertEqual(
            set(_waiting_emails().values_list("recipient_user_id", flat=True)),
            {self.support.pk, self.trust.pk, self.super_admin.pk},
        )

        # Second member message in the same wait sends nothing extra.
        services.send_from_member(self.member, draft("Still here"))
        self.assertEqual(_waiting_emails().count(), 3)
        self.assertEqual(
            ScheduledJob.objects.filter(
                kind=ScheduledJob.Kind.SUPPORT_FOLLOW_UP,
                payload__step=follow_ups.STEP_REMIND,
            ).count(),
            1,
        )

        # Once assigned, only the assignee is emailed on the next wait.
        last_id = SupportMessage.objects.order_by("-pk").values_list("pk", flat=True).first()
        services.reply(self.support, self.member.pk, draft("Working on it"), seen=last_id)
        OutboundMessage.objects.all().delete()
        services.send_from_member(self.member, draft("Thanks, one more question"))
        self.assertEqual(
            list(_waiting_emails().values_list("recipient_user_id", flat=True)),
            [self.support.pk],
        )

        # Assignee who turns alerts OFF suppresses the initial email to others.
        StaffAlertSetting.objects.create(user=self.support, mode=StaffAlertSetting.Mode.OFF)
        last_id = SupportMessage.objects.order_by("-pk").values_list("pk", flat=True).first()
        services.reply(self.support, self.member.pk, draft("Got it"), seen=last_id)
        OutboundMessage.objects.all().delete()
        services.send_from_member(self.member, draft("Again"))
        self.assertEqual(_waiting_emails().count(), 0)

        # Assignee who lost the role falls back to everyone else with answer_support.
        assign_admin_roles(self.support, ["ops"])
        last_id = SupportMessage.objects.order_by("-pk").values_list("pk", flat=True).first()
        services.take(self.trust, self.member.pk)
        services.reply(self.trust, self.member.pk, draft("Taking over"), seen=last_id)
        assign_admin_roles(self.trust, ["finance"])
        OutboundMessage.objects.all().delete()
        services.send_from_member(self.member, draft("Anyone there?"))
        self.assertEqual(
            set(_waiting_emails().values_list("recipient_user_id", flat=True)),
            {self.super_admin.pk},
        )

        # Own case never emails the staff member about themselves.
        assign_admin_roles(self.trust, ["trust_verification"])
        OutboundMessage.objects.all().delete()
        services.send_from_member(self.trust, draft("My own question"))
        self.assertEqual(
            set(_waiting_emails().values_list("recipient_user_id", flat=True)),
            {self.super_admin.pk},
        )

    def test_reminder_after_20_minutes_next_9am_and_nothing_after_answer(self):
        # Open hours: 10:00 Algiers -> reminder at 10:20 Algiers.
        open_now = datetime(2026, 12, 23, 10, 0, tzinfo=hours.ZONE)
        with patch("django.utils.timezone.now", return_value=open_now):
            msg, _ = services.send_from_member(self.member, draft("Daytime"))
        thread = SupportThread.objects.get(member=self.member)
        job = ScheduledJob.objects.get(
            kind=ScheduledJob.Kind.SUPPORT_FOLLOW_UP,
            payload__step=follow_ups.STEP_REMIND,
            payload__id=thread.pk,
        )
        self.assertEqual(job.run_at, open_now + timedelta(minutes=20))

        # Assign to support; the reminder still reaches everyone eligible.
        SupportThread.objects.filter(pk=thread.pk).update(assignee=self.support)
        OutboundMessage.objects.all().delete()
        self.assertEqual(follow_ups.handle_job(job.payload), "reminded")
        self.assertEqual(
            set(_waiting_emails().values_list("recipient_user_id", flat=True)),
            {self.support.pk, self.trust.pk, self.super_admin.pk},
        )
        self.assertTrue(all(m.context["reminder"] for m in _waiting_emails()))

        # After an answer (even if a new wait started later), the old reminder does nothing.
        services.reply(self.support, self.member.pk, draft("Answered"), seen=msg.pk)
        services.send_from_member(self.member, draft("New wait"))
        OutboundMessage.objects.all().delete()
        self.assertEqual(follow_ups.handle_job(job.payload), "answered")
        self.assertEqual(_waiting_emails().count(), 0)

        # After hours: 21:50 Algiers (+20m = 22:10) -> next day 09:00 Algiers.
        late_member = make_member("late")
        late_now = datetime(2026, 12, 23, 21, 50, tzinfo=hours.ZONE)
        with patch("django.utils.timezone.now", return_value=late_now):
            services.send_from_member(late_member, draft("Nighttime"))
        late_thread = SupportThread.objects.get(member=late_member)
        late_job = ScheduledJob.objects.get(
            kind=ScheduledJob.Kind.SUPPORT_FOLLOW_UP,
            payload__step=follow_ups.STEP_REMIND,
            payload__id=late_thread.pk,
        )
        self.assertEqual(late_job.run_at, datetime(2026, 12, 24, 9, 0, tzinfo=hours.ZONE))

    @override_settings(FRONTEND_BASE_URL="https://wassla.example")
    def test_render_support_waiting_states_link_footnote_and_privacy(self):
        on_way, _ = make_deal(self.client, "em-way", in_carriage=True)
        delivered, _ = make_deal(self.client, "em-del", delivered=True)
        expired, _ = make_deal(self.client, "em-exp", expired_window=True)
        disputed, _ = make_deal(self.client, "em-dsp", disputed=True)

        cases = (
            (self.member, None, False, "No delivery"),
            (on_way.sender, on_way.deal, False, "On its way"),
            (
                delivered.sender,
                delivered.deal,
                False,
                f"Delivered, dispute possible until {format_utc_datetime(delivered.deal.protection_ends_at, 'en')}",
            ),
            (disputed.sender, disputed.deal, True, "In a dispute"),
            (expired.sender, expired.deal, False, "No delivery"),
        )
        with patch_chat_url():
            for member, deal, reminder, expected_about in cases:
                with self.subTest(expected_about=expected_about, reminder=reminder):
                    OutboundMessage.objects.all().delete()
                    services.send_from_member(
                        member,
                        draft("Secret body text", deal_id=deal.pk if deal else None),
                    )
                    mail = _waiting_emails().first()
                    # Forced English even if language were set to Arabic.
                    mail.language = "ar"
                    if reminder:
                        mail.context = {**mail.context, "reminder": True}
                    subject, text, html = outbox.render_parts(mail)
                    expected_subject = (
                        "Still waiting for Wassla Support"
                        if reminder
                        else "Someone is waiting for Wassla Support"
                    )
                    self.assertEqual(subject, expected_subject)
                    url = f"https://wassla.example/admin/support/{member.pk}/"
                    footnote = (
                        "Page doesn't open? Turn on Tailscale, then tap again. "
                        "No names or messages in this email, on purpose."
                    )
                    for part, expected_footnote in (
                        (text, footnote),
                        (html, escape(footnote, quote=True)),
                    ):
                        self.assertIn("Waiting since", part)
                        self.assertIn("About", part)
                        self.assertIn(expected_about, part)
                        self.assertIn("Open the chat", part)
                        self.assertIn(url, part)
                        self.assertIn(expected_footnote, part)
                        for secret in (
                            "Secret body text",
                            member.full_name,
                            member.email,
                            "Lina Staffname",
                            "Omar Staffname",
                            "Sara Staffname",
                        ):
                            self.assertNotIn(secret, part)
                    self.assertNotIn("Secret body text", json.dumps(mail.context))

        # No link when FRONTEND_BASE_URL is not HTTPS.
        with override_settings(FRONTEND_BASE_URL="http://wassla.example"), patch_chat_url() as mocked:
            _, text, html = outbox.render_parts(_waiting_emails().first())
            mocked.assert_not_called()
            self.assertNotIn("/admin/support/", text)
            self.assertNotIn("/admin/support/", html)

    def test_send_time_refusals_and_direct_dispatch(self):
        services.send_from_member(self.member, draft("Need help"))
        thread = SupportThread.objects.get(member=self.member)
        mails = {m.recipient_user_id: m for m in _waiting_emails()}

        # Valid direct send bypasses Redis stream.
        with (
            override_settings(
                TRANSACTIONAL_EMAIL_ENABLED=True,
                FRONTEND_BASE_URL="https://wassla.example",
            ),
            patch_chat_url(),
            patch.object(outbox, "_xadd_email") as stream,
            patch.object(outbox, "_send_email_via_provider") as send,
        ):
            self.assertEqual(
                outbox.dispatch_message(message_id=mails[self.super_admin.pk].pk),
                "dispatched",
            )
            stream.assert_not_called()
            send.assert_called_once()

        # Refusals: missing user, lost role, email changed, opted out.
        missing = OutboundMessage.objects.create(
            kind=OutboundMessage.Kind.SUPPORT_WAITING,
            key="sup-ref:missing",
            to_email="nobody@example.test",
            context={"thread_id": thread.pk, "waiting_since": thread.waiting_since.isoformat()},
        )
        assign_admin_roles(self.support, ["ops"])
        User.objects.filter(pk=self.trust.pk).update(email="moved@example.test")
        StaffAlertSetting.objects.create(user=self.super_admin, mode=StaffAlertSetting.Mode.OFF)
        opted_out_mail = OutboundMessage.objects.create(
            kind=OutboundMessage.Kind.SUPPORT_WAITING,
            key="sup-ref:optout",
            to_email=self.super_admin.email,
            recipient_user_id=self.super_admin.pk,
            context={"thread_id": thread.pk, "waiting_since": thread.waiting_since.isoformat()},
        )
        # Answered thread cancels a still-eligible staff alert.
        re_enabled = make_staff("support", "sup2")
        answered_mail = OutboundMessage.objects.create(
            kind=OutboundMessage.Kind.SUPPORT_WAITING,
            key="sup-ref:answered",
            to_email=re_enabled.email,
            recipient_user_id=re_enabled.pk,
            context={"thread_id": thread.pk, "waiting_since": thread.waiting_since.isoformat()},
        )
        # Also moved-on wait (newer waiting_since).
        old_since = (thread.waiting_since - timedelta(minutes=5)).isoformat()
        stale_mail = OutboundMessage.objects.create(
            kind=OutboundMessage.Kind.SUPPORT_WAITING,
            key="sup-ref:stale",
            to_email=re_enabled.email,
            recipient_user_id=re_enabled.pk,
            context={"thread_id": thread.pk, "waiting_since": old_since},
        )

        expected = [
            (missing, "support_waiting_recipient_missing"),
            (mails[self.support.pk], "support_waiting_recipient_inactive"),
            (mails[self.trust.pk], "support_waiting_email_changed"),
            (opted_out_mail, "support_waiting_opted_out"),
            (stale_mail, "support_waiting_answered"),
        ]
        with (
            override_settings(TRANSACTIONAL_EMAIL_ENABLED=True),
            patch.object(outbox, "_send_email_via_provider") as send,
        ):
            for mail, reason in expected:
                self.assertEqual(outbox.dispatch_message(message_id=mail.pk), "cancelled")
                mail.refresh_from_db()
                self.assertEqual((mail.status, mail.last_error), (OutboundMessage.Status.CANCELLED, reason))

            last_id = SupportMessage.objects.order_by("-pk").values_list("pk", flat=True).first()
            services.reply(re_enabled, self.member.pk, draft("Answered"), seen=last_id)
            self.assertEqual(outbox.dispatch_message(message_id=answered_mail.pk), "cancelled")
            answered_mail.refresh_from_db()
            self.assertEqual(answered_mail.last_error, "support_waiting_answered")
            send.assert_not_called()

    def test_failed_support_waiting_and_its_job_are_excluded_from_alert_cases(self):
        failed = OutboundMessage.objects.create(
            kind=OutboundMessage.Kind.SUPPORT_WAITING,
            key="sup-fail:1",
            to_email=self.support.email,
            status=OutboundMessage.Status.FAILED,
        )
        now = timezone.now()
        ScheduledJob.objects.create(
            key="sup-fail-job:1",
            kind=ScheduledJob.Kind.OUTBOUND_MESSAGE,
            payload={"message_id": failed.pk},
            run_at=now,
            status=ScheduledJob.Status.FAILED,
            completed_at=now,
        )
        cases = worklist.alert_cases(self.super_admin)
        self.assertNotIn(str(failed.pk), [i for i, _ in cases["email"]])
        self.assertEqual(cases["jobs"], [])


class SupportUnreadAndAutoSolveTests(SupportEmailsTestBase):
    def test_unread_email_once_after_30_minutes_never_when_read_and_no_content(self):
        r1, _ = services.reply(self.support, self.member.pk, draft("Secret answer one"), seen=0)
        services.reply(self.support, self.member.pk, draft("Secret answer two"), seen=0)
        jobs = list(
            ScheduledJob.objects.filter(
                kind=ScheduledJob.Kind.SUPPORT_FOLLOW_UP,
                payload__step=follow_ups.STEP_UNREAD,
            )
        )
        self.assertEqual(len(jobs), 1)
        self.assertEqual(jobs[0].run_at, r1.created_at + follow_ups.UNREAD_AFTER)

        # Unread: enqueues once even if the job runs twice.
        self.assertEqual(follow_ups.handle_job(jobs[0].payload), "emailed")
        self.assertEqual(follow_ups.handle_job(jobs[0].payload), "emailed")
        self.assertEqual(_answer_emails().count(), 1)
        mail = _answer_emails().first()
        self.assertNotIn(mail.kind, outbox._DIRECT_PROVIDER_KINDS)
        for lang, expected_subject, expected_body in (
            ("en", "Wassla Support answered you", "Open the app to read the answer."),
            ("fr", "Le support Wassla vous a répondu", "Ouvrez l'application pour lire la réponse."),
            ("ar", "ردّ عليك دعم Wassla", "افتح التطبيق لقراءة الردّ."),
        ):
            mail.language = lang
            subject, text, html = outbox.render_parts(mail)
            self.assertEqual(subject, expected_subject)
            for part, expected_line in (
                (text, expected_body),
                (html, escape(expected_body, quote=True)),
            ):
                self.assertIn(expected_line, part)
                for secret in ("Secret answer one", "Secret answer two", self.member.full_name, self.support.full_name):
                    self.assertNotIn(secret, part)

        # Read before the job runs: no email.
        other = make_member("reader")
        r_read, _ = services.reply(self.support, other.pk, draft("Hello"), seen=0)
        read_job = ScheduledJob.objects.get(
            kind=ScheduledJob.Kind.SUPPORT_FOLLOW_UP,
            payload__step=follow_ups.STEP_UNREAD,
            payload__id=r_read.pk,
        )
        services.mark_read(other.pk, [r_read.pk])
        self.assertEqual(follow_ups.handle_job(read_job.payload), "read")
        self.assertEqual(_answer_emails().count(), 1)

    def test_auto_solve_after_7_days_only_if_nothing_followed(self):
        r1, _ = services.reply(self.support, self.member.pk, draft("Anything else?"), seen=0)
        job = ScheduledJob.objects.get(
            kind=ScheduledJob.Kind.SUPPORT_FOLLOW_UP,
            payload__step=follow_ups.STEP_SOLVE,
            payload__id=r1.pk,
        )
        self.assertEqual(job.run_at, r1.created_at + follow_ups.SOLVED_AFTER)
        self.assertEqual(follow_ups.handle_job(job.payload), "solved")
        thread = SupportThread.objects.get(member=self.member)
        self.assertEqual(thread.state, SupportThread.State.SOLVED)
        self.assertIsNone(thread.assignee_id)
        line = SupportMessage.objects.filter(thread=thread).order_by("-pk").first()
        self.assertEqual((line.kind, line.author_id), (SupportMessage.Kind.SOLVED, None))

        # A follow-up message prevents the old 7-day job from solving it.
        m_other = make_member("busy")
        r2, _ = services.reply(self.support, m_other.pk, draft("First"), seen=0)
        job2 = ScheduledJob.objects.get(
            kind=ScheduledJob.Kind.SUPPORT_FOLLOW_UP,
            payload__step=follow_ups.STEP_SOLVE,
            payload__id=r2.pk,
        )
        services.send_from_member(m_other, draft("Still need help"))
        self.assertEqual(follow_ups.handle_job(job2.payload), "moved_on")
        self.assertEqual(
            SupportThread.objects.get(member=m_other).state,
            SupportThread.State.WAITING_US,
        )
