"""The console's Email queue: whom an email is for, and what staff decide."""

from datetime import timedelta
from unittest.mock import patch

from django.contrib.auth import get_user_model
from django.contrib.auth.models import Group, Permission
from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone

from apps.admin_panel import worklist
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import admin_permission
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.notifications import outbox
from apps.notifications.models import OutboundMessage

Status = OutboundMessage.Status


@override_settings(
    STORAGES={
        "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
        "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
    }
)
class EmailQueueTests(TestCase):
    def setUp(self):
        self.failed = [self.email(index, Status.FAILED) for index in range(3)]
        self.waiting = self.email(9, Status.PENDING)
        self.url = reverse("admin_console:email-decide")
        self.list_url = f'{reverse("admin_console:email")}?status=failed'

    def email(self, index, status):
        return OutboundMessage.objects.create(
            key=f"queue-{index}",
            kind=OutboundMessage.Kind.REFUND_STATUS,
            to_email=f"currency-test-{index}@example.com",
            status=status,
            last_error="provider_permanent" if status == Status.FAILED else "",
        )

    def operator(self, *capabilities):
        user = get_user_model().objects.create_user(
            username="mail@example.test", email="mail@example.test", is_staff=True
        )
        group = Group.objects.create(name="mail-operator")
        for capability in capabilities:
            app, code = admin_permission(capability).split(".")
            group.permissions.add(
                Permission.objects.get(content_type__app_label=app, codename=code)
            )
        user.groups.add(group)
        staff_login(self.client, user)
        return user

    def decide(self, **data):
        return self.client.post(
            self.url,
            {"reason": "Test addresses", "confirm": "on", "which": "ticked", "action": "close", **data},
        )

    def statuses(self):
        return [OutboundMessage.objects.get(pk=email.pk).status for email in self.failed]

    def detail(self, email):
        return self.client.get(reverse("admin_console:email-detail", args=(email.pk,)))

    def test_ticked_emails_are_closed_and_audited_and_the_others_stay(self):
        actor = self.operator("view_provider_health", "manage_lifecycle")
        page = self.client.get(self.list_url)
        self.assertContains(
            page, f'name="message_ids" value="{self.failed[0].pk}" form="decide-emails"'
        )
        response = self.decide(
            message_ids=[self.failed[0].pk], page_ids=[email.pk for email in self.failed]
        )
        self.assertRedirects(response, self.list_url)
        self.assertEqual(self.statuses(), [Status.CANCELLED, Status.FAILED, Status.FAILED])
        entry = AdminAuditLog.objects.get(action="outbound_message.closed")
        self.assertEqual((entry.actor, entry.reason), (actor, "Test addresses"))
        self.assertEqual(entry.before, {"status": "failed", "error": "provider_permanent"})
        self.assertEqual(entry.after, {"status": "cancelled"})

    def test_the_whole_page_is_closed_at_once_and_leaves_the_work_list(self):
        self.operator("view_provider_health", "reconcile_finance")
        self.decide(which="page", page_ids=[email.pk for email in self.failed])
        self.assertEqual(self.statuses(), [Status.CANCELLED] * 3)
        self.assertFalse(worklist._email().exists())
        self.assertEqual(AdminAuditLog.objects.filter(action="outbound_message.closed").count(), 3)
        self.assertNotContains(self.client.get(self.list_url), "With the failed emails")

    def test_trying_again_hands_the_email_to_the_sweep_once(self):
        self.operator("view_provider_health", "manage_lifecycle")
        email = self.failed[0]
        response = self.decide(which="one", action="retry", message_ids=[email.pk])
        self.assertRedirects(response, reverse("admin_console:email-detail", args=(email.pk,)))
        email.refresh_from_db()
        self.assertEqual((email.status, email.attempts, email.last_error), (Status.PENDING, 0, ""))
        self.assertTrue(
            AdminAuditLog.objects.filter(action="outbound_message.retry_queued").exists()
        )
        OutboundMessage.objects.filter(pk=self.waiting.pk).delete()
        with (
            override_settings(TRANSACTIONAL_EMAIL_ENABLED=True),
            patch.object(outbox, "_xadd_email", side_effect=lambda **sent: sent["event_id"]) as send,
        ):
            outbox.dispatch_due_messages()
            outbox.dispatch_due_messages()
        send.assert_called_once()
        self.assertEqual(send.call_args.kwargs["to"], email.to_email)
        # Pressed twice: the second press changes nothing.
        self.decide(which="one", action="retry", message_ids=[email.pk])
        self.assertEqual(
            AdminAuditLog.objects.filter(action="outbound_message.retry_queued").count(), 1
        )

    def test_one_that_is_too_old_to_send_refuses_the_set_but_can_be_closed(self):
        self.operator("view_provider_health", "manage_lifecycle")
        ids = [email.pk for email in self.failed]
        OutboundMessage.objects.filter(pk=ids[1]).update(
            created_at=timezone.now() - timedelta(days=3)
        )
        self.decide(action="retry", message_ids=ids)
        self.assertEqual(self.statuses(), [Status.FAILED] * 3)
        page = self.detail(self.failed[1])
        self.assertContains(page, "too old to be sent again")
        self.assertNotContains(page, 'value="retry"')
        self.decide(message_ids=ids)
        self.assertEqual(self.statuses(), [Status.CANCELLED] * 3)

    def test_an_email_that_is_not_failed_refuses_the_whole_set(self):
        self.operator("view_provider_health", "manage_lifecycle")
        for action in ("close", "retry"):
            for other in (self.waiting.pk, 999_999):
                self.decide(action=action, message_ids=[self.failed[0].pk, other])
                self.assertEqual(self.statuses(), [Status.FAILED] * 3)
        self.waiting.refresh_from_db()
        self.assertEqual(self.waiting.status, Status.PENDING)

    def test_nothing_chosen_no_reason_or_no_confirmation_changes_nothing(self):
        self.operator("view_provider_health", "manage_lifecycle")
        chosen = [self.failed[0].pk]
        for data in (
            {},
            {"which": "one"},
            {"message_ids": ["x"]},
            {"message_ids": chosen, "action": "delete"},
            {"message_ids": chosen, "reason": " "},
            {"message_ids": chosen, "confirm": ""},
        ):
            with self.subTest(data=data):
                self.decide(**data)
                self.assertEqual(self.statuses(), [Status.FAILED] * 3)

    def test_only_staff_who_decide_jobs_may_decide(self):
        self.operator("view_provider_health")
        self.assertNotContains(self.client.get(self.list_url), "With the failed emails")
        self.assertNotContains(self.detail(self.failed[0]), "<h2>Decide</h2>")
        for action in ("close", "retry"):
            response = self.decide(action=action, message_ids=[self.failed[0].pk])
            self.assertEqual(response.status_code, 403)
        self.assertEqual(self.statuses(), [Status.FAILED] * 3)

    def test_the_form_is_only_on_the_failed_tab(self):
        self.operator("view_provider_health", "manage_lifecycle")
        page = self.client.get(reverse("admin_console:email"))
        self.assertNotContains(page, "With the failed emails")
        self.assertNotContains(self.detail(self.waiting), "<h2>Decide</h2>")

    def test_an_address_shows_only_to_staff_whose_other_pages_show_it(self):
        member = get_user_model().objects.create_user(
            username="lina@example.test", email="lina@example.test", full_name="Lina B"
        )
        account = self.email(20, Status.FAILED)
        OutboundMessage.objects.filter(pk=account.pk).update(
            to_email=member.email, recipient_user=member
        )
        recipient = self.email(21, Status.FAILED)
        OutboundMessage.objects.filter(pk=recipient.pk).update(
            kind=OutboundMessage.Kind.RECIPIENT_DELIVERY_CODE, to_email="aunt@example.test"
        )
        cases = (
            ((), (False, False)),
            (("view_users",), (True, False)),
            (("view_payment_attempts",), (True, True)),
        )
        for number, (more, (sees_member, sees_guest)) in enumerate(cases):
            with self.subTest(more=more):
                get_user_model().objects.filter(username="mail@example.test").delete()
                Group.objects.filter(name="mail-operator").delete()
                self.operator("view_provider_health", *more)
                for page in (self.client.get(self.list_url), self.detail(account)):
                    (self.assertContains if sees_member else self.assertNotContains)(
                        page, "lina@example.test"
                    )
                for page in (self.client.get(self.list_url), self.detail(self.failed[0])):
                    (self.assertContains if sees_guest else self.assertNotContains)(
                        page, "currency-test-0@example.com"
                    )
                for page in (self.client.get(self.list_url), self.detail(recipient)):
                    self.assertNotContains(page, "aunt@example.test")
                self.assertContains(self.detail(recipient), "a•••@example.test")
