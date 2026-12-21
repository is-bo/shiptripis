from unittest.mock import patch

from django.contrib.auth import get_user_model
from django.contrib.auth.models import Group, Permission
from django.test import TestCase, override_settings

from apps.admin_panel.permissions import admin_permission
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.finance.models import PaymentProviderEvent


@override_settings(
    STORAGES={
        "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
        "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
    }
)
class SystemConsoleTests(TestCase):
    def operator(self, *capabilities):
        user = get_user_model().objects.create_user(
            username="system-operator@example.test", email="system-operator@example.test", is_staff=True
        )
        group = Group.objects.create(name="system-operator")
        for capability in capabilities:
            app, code = admin_permission(capability).split(".")
            group.permissions.add(Permission.objects.get(content_type__app_label=app, codename=code))
        user.groups.add(group)
        staff_login(self.client, user)

    def page(self):
        with (
            patch("apps.admin_panel.console_views._database_status", return_value={}),
            patch("apps.admin_panel.console_views._redis_status", return_value={}),
            patch("apps.admin_panel.console_views._storage_rows", return_value=[]),
            patch("apps.admin_panel.console_views._provider_rows", return_value=[]),
            patch("apps.admin_panel.console_views.route_provider_status", return_value={}),
        ):
            return self.client.get("/admin/system/")

    def test_jobs_only_operator_cannot_see_email_or_finance(self):
        self.operator("view_scheduled_jobs", "view_finance_summary")
        page = self.page()
        self.assertEqual(page.status_code, 200)
        self.assertContains(page, "Background jobs")
        self.assertNotContains(page, "Transactional delivery")
        self.assertNotContains(page, "Finance queues")
        self.assertNotContains(page, "/admin/system/email/")
        self.assertNotContains(page, "Open geography catalogue")

    def test_finance_counts_use_default_environment_and_capabilities(self):
        self.operator("view_provider_health", "view_finance_summary", "view_provider_events")
        for mode in ("test", "live", "live"):
            PaymentProviderEvent.objects.create(
                provider="stripe", provider_mode=mode, provider_event_id=f"{mode}-{PaymentProviderEvent.objects.count()}",
                processing_result=PaymentProviderEvent.ProcessingResult.RETRYABLE,
            )
        with patch("apps.admin_panel.finance_dashboard.default_mode", return_value="test"):
            page = self.page()
        self.assertEqual(page.context["finance"], {"provider_retryable": 1, "provider_failed": 0})
        self.assertContains(page, "Finance queues · test")
        self.assertNotContains(page, "Refunds needing a person")
        self.assertNotContains(page, "Payouts eligible to send")
