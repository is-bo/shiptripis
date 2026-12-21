import re

from django.contrib.auth import get_user_model
from django.contrib.auth.models import Group, Permission
from django.test import TestCase, override_settings

from apps.admin_panel.permissions import admin_permission
from apps.admin_panel.tests.two_step_helpers import staff_login


@override_settings(
    STORAGES={
        "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
        "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
    }
)
class SettingsConsoleTests(TestCase):
    def setUp(self):
        self.owner = get_user_model().objects.create_superuser(
            username="settings-owner@example.test", email="settings-owner@example.test"
        )
        staff_login(self.client, self.owner)

    def test_settings_switches_and_confirmations_are_distinct(self):
        page = self.client.get("/admin/settings/")
        self.assertEqual(page.status_code, 200)
        html = page.content.decode()
        for name in ("stripe_enabled", "manual_eur_enabled", "sea_legs_enabled"):
            tag = re.search(rf'<input[^>]*name="{name}"[^>]*>', html)
            self.assertIsNotNone(tag)
            self.assertIn('role="switch"', tag.group())
        confirm = re.search(r'<input[^>]*name="confirm"[^>]*>', html)
        self.assertIsNotNone(confirm)
        self.assertNotIn('role="switch"', confirm.group())
        self.assertContains(page, 'href="#st-settings-catalogue"')
        self.assertContains(page, "Open parcel catalogue")

    def test_invalid_change_keeps_errors_and_requires_confirmation(self):
        page = self.client.post(
            "/admin/settings/",
            {"action": "payout", "manual_eur_enabled": "on", "reason": "Review"},
        )
        self.assertEqual(page.status_code, 200)
        self.assertIn("confirm", page.context["payout_form"].errors)
        self.assertContains(page, "This field is required.")

    def test_viewer_cannot_save_settings(self):
        viewer = get_user_model().objects.create_user(
            username="settings-viewer@example.test", email="settings-viewer@example.test", is_staff=True
        )
        group = Group.objects.create(name="settings-viewer")
        app_label, codename = admin_permission("view_settings").split(".")
        group.permissions.add(Permission.objects.get(content_type__app_label=app_label, codename=codename))
        viewer.groups.add(group)
        staff_login(self.client, viewer)
        page = self.client.get("/admin/settings/")
        self.assertEqual(page.status_code, 200)
        self.assertContains(page, "Your role can read these settings")
        self.assertNotContains(page, "Save payout settings")
        self.assertEqual(self.client.post("/admin/settings/", {"action": "payout"}).status_code, 403)
