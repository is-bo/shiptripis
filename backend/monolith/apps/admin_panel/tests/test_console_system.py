from unittest.mock import patch

from django.contrib.auth import get_user_model
from django.contrib.auth.models import Group, Permission
from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone

from apps.admin_panel.permissions import admin_permission
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.finance.models import PaymentProviderEvent, ScheduledJob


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
        self.assertNotContains(page, "<h2>Emails</h2>")
        self.assertNotContains(page, "<h2>Money</h2>")
        self.assertNotContains(page, "/admin/system/email/")
        self.assertNotContains(page, "Open places and routes")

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
        self.assertContains(page, '<h2>Money</h2><span class="n">Test money</span>')
        self.assertNotContains(page, "Refunds to finish by hand")
        self.assertNotContains(page, "Payouts to send")

    def job_cases(self):
        cases = (
            (ScheduledJob.Kind.ATTEMPT_EXPIRY, "attempt_id", "Payment attempt", "admin_console:payment-detail"),
            (ScheduledJob.Kind.REFUND_RECONCILE, "refund_id", "Refund", "admin_console:refund-detail"),
            (ScheduledJob.Kind.PAYOUT_RELEASE_CHECK, "payout_id", "Payout", "admin_console:payout-detail"),
            (ScheduledJob.Kind.DELIVERY_CODE_RELEASE, "deal_id", "Delivery", "admin_console:deal-detail"),
            (ScheduledJob.Kind.OUTBOUND_MESSAGE, "message_id", "Message", None),
            (ScheduledJob.Kind.PROVIDER_EVENT_PROCESS, "event_id", "Provider event", None),
            (ScheduledJob.Kind.DEPOSIT_EXPIRY_REFUND, "delivery_request_id", "Parcel", None),
        )
        jobs = []
        for index, (kind, field, label, route) in enumerate(cases):
            target = 90000 + index
            job = ScheduledJob.objects.create(
                kind=kind, key=f"system-visibility-{index}",
                payload={field: target}, run_at=timezone.now(),
            )
            url = reverse(route, args=(target,)) if route else ""
            if kind == ScheduledJob.Kind.OUTBOUND_MESSAGE:
                url = f'{reverse("admin_console:email")}?q={target}'
            if kind == ScheduledJob.Kind.DEPOSIT_EXPIRY_REFUND:
                url = reverse("admin_console:requests")
            jobs.append((job, f"{label} {target}", url))
        return jobs

    def test_job_related_objects_are_hidden_without_destination_permissions(self):
        self.operator("view_scheduled_jobs", "view_payouts")
        jobs = self.job_cases()
        listing = self.client.get(reverse("admin_console:jobs"))
        for job, label, url in jobs:
            with self.subTest(label=label):
                detail = self.client.get(reverse("admin_console:job-detail", args=(job.pk,)))
                for page in (listing, detail):
                    self.assertContains(page, f"Job {job.pk}")
                    self.assertNotContains(page, label)
                    if url:
                        self.assertNotContains(page, f'href="{url}"')

    def test_job_related_objects_are_visible_with_destination_permissions(self):
        self.operator(
            "view_scheduled_jobs", "view_payment_attempts", "issue_refunds",
            "view_payouts", "view_payout_sensitive", "view_payout_evidence",
            "view_deals", "view_provider_health",
            "view_provider_events", "view_requests",
        )
        jobs = self.job_cases()
        listing = self.client.get(reverse("admin_console:jobs"))
        for job, label, url in jobs:
            with self.subTest(label=label):
                detail = self.client.get(reverse("admin_console:job-detail", args=(job.pk,)))
                for page in (listing, detail):
                    self.assertContains(page, label)
                    if url:
                        self.assertContains(page, f'href="{url}"')

    def test_non_ascii_and_oversized_digit_queries_do_not_crash(self):
        from apps.admin_helper.views import _limit
        from apps.admin_panel.finance_dashboard import _row_pk
        from apps.admin_panel.utils import parse_positive_id

        self.operator("view_provider_health", "view_disputes", "view_ratings")
        for bad in ("²", "٠١٢", "9" * 200):
            assert self.client.get(reverse("admin_console:email"), {"q": bad}).status_code == 200
            assert self.client.get(reverse("admin_console:disputes"), {"user_id": bad}).status_code == 200
            assert parse_positive_id(bad) is None
            assert _limit(bad) is None
            assert _row_pk({"row_reference": f"PAYOUT-{bad}"}, "PAYOUT") is None
        # Staff API ratings user_id returns 400 rather than 500.
        assert self.client.get("/api/admin/ratings", {"user_id": "²"}).status_code == 400
        assert parse_positive_id("42") == 42
        assert _row_pk({"row_reference": "PAYOUT-42"}, "PAYOUT") == 42
