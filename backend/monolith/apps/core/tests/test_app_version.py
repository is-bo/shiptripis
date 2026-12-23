"""The oldest Android build the server accepts: the rule, the public read and the form."""

from __future__ import annotations

from django.test import SimpleTestCase, TestCase, override_settings
from django.urls import reverse
from rest_framework.test import APIClient

from apps.accounts.models import User
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.marketplace_policy import InvalidMarketplacePolicy, MarketplacePolicy
from apps.core.models import BusinessSettingsVersion
from apps.discovery.tests.support import STATIC_STORES, activate_marketplace

URL = "/api/app/version"


class MinimumBuildPolicyTests(SimpleTestCase):
    def test_nobody_is_stopped_by_default(self):
        self.assertEqual(MarketplacePolicy.from_section(None).minimum_android_build, 0)

    def test_only_a_whole_number_in_range_is_accepted(self):
        for build in (0, 7, 100_000):
            policy = MarketplacePolicy.from_section({"minimum_android_build": build})
            self.assertEqual(policy.minimum_android_build, build)
        for build in (-1, 100_001, "7", 7.0, True, None):
            with self.subTest(build=build), self.assertRaises(InvalidMarketplacePolicy):
                MarketplacePolicy.from_section({"minimum_android_build": build})


class AppVersionViewTests(TestCase):
    def setUp(self):
        self.client = APIClient()

    def test_a_guest_reads_the_number_and_nothing_else(self):
        self.assertEqual(self.client.get(URL).json(), {"minimum_android_build": 0})

        activate_marketplace({"minimum_android_build": 7})

        response = self.client.get(URL)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), {"minimum_android_build": 7})

    def test_it_is_read_only(self):
        self.assertEqual(self.client.post(URL, {"minimum_android_build": 9}).status_code, 405)

    def test_without_active_settings_it_stops_nobody(self):
        BusinessSettingsVersion.objects.filter(
            status=BusinessSettingsVersion.Status.ACTIVE
        ).update(status=BusinessSettingsVersion.Status.RETIRED)

        response = self.client.get(URL)

        self.assertEqual(response.status_code, 503)
        self.assertNotIn("minimum_android_build", response.json())


@override_settings(STORAGES=STATIC_STORES)
class MinimumBuildFormTests(TestCase):
    def setUp(self):
        self.admin = User.objects.create_user(
            username="owner@example.com",
            email="owner@example.com",
            password="Sup3rStrongPass!",
            is_staff=True,
        )
        assign_admin_roles(self.admin, ["super_admin"])
        staff_login(self.client, self.admin)
        self.url = reverse("admin_console:settings") + "?section=marketplace"

    def _save(self, build):
        form = self.client.get(self.url).context["marketplace_form"]
        data = {name: value for name, value in form.initial.items() if value is not False}
        data.update(
            action="marketplace",
            minimum_android_build=build,
            reason="1.0.5 cannot post",
            confirm="on",
        )
        return self.client.post(self.url, data)

    def test_saving_is_audited_and_listed_in_the_earlier_versions(self):
        self.assertEqual(self._save(7).status_code, 302)

        self.assertEqual(APIClient().get(URL).json(), {"minimum_android_build": 7})
        audit = AdminAuditLog.objects.get(action="settings.version_created")
        self.assertEqual(audit.after["marketplace.minimum_android_build"], 7)
        self.assertEqual(audit.reason, "1.0.5 cannot post")
        self.assertContains(
            self.client.get(self.url), "Oldest Android build that still works 0 to 7"
        )

    def test_a_number_out_of_range_saves_nothing(self):
        for build in ("-1", "100001", ""):
            with self.subTest(build=build):
                self.assertEqual(self._save(build).status_code, 200)
        self.assertFalse(AdminAuditLog.objects.filter(action="settings.version_created").exists())
