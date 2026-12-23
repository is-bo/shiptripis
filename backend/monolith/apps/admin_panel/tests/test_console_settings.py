import re

from django.contrib.auth import get_user_model
from django.contrib.auth.models import Group, Permission
from django.test import TestCase, override_settings

from apps.admin_panel.console_settings import percent_label
from apps.admin_panel.permissions import admin_permission
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.business_settings import calculate_offer_economics, get_active_business_settings
from apps.core.models import BusinessSettingsVersion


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

    def section(self, name):
        page = self.client.get("/admin/settings/", {"section": name})
        self.assertEqual(page.status_code, 200)
        return page

    def test_settings_switches_and_confirmations_are_distinct(self):
        for section, names in (
            ("providers", ("stripe_enabled", "manual_eur_enabled")),
            ("marketplace", ("sea_legs_enabled",)),
            ("helper", ("enabled",)),
        ):
            page = self.section(section)
            html = page.content.decode()
            for name in names:
                tag = re.search(rf'<input[^>]*name="{name}"[^>]*>', html)
                self.assertIsNotNone(tag)
                self.assertIn('role="switch"', tag.group())
            confirm = re.search(r'<input[^>]*name="confirm"[^>]*>', html)
            self.assertIsNotNone(confirm)
            self.assertNotIn('role="switch"', confirm.group())
            self.assertContains(page, 'href="/admin/settings/catalogue/"')
            self.assertContains(page, "Parcel catalogue")

    def test_every_subject_has_its_page_and_an_unknown_one_is_not_found(self):
        for section, heading in (
            ("pricing", "Change the pricing"),
            ("boost", "Change the boost fee"),
            ("rate", "Change the exchange rate"),
            ("providers", "Who may take payments"),
            ("marketplace", "What members see on Home"),
            ("retention", "Keep after the last case is closed"),
            ("helper", "AI helpers of the staff"),
            ("all", "Delivery and protection"),
        ):
            page = self.section(section)
            self.assertContains(page, heading)
            self.assertContains(page, f'href="?section={section}" aria-current="page"')
        self.assertContains(self.client.get("/admin/settings/"), "Change the pricing")
        self.assertEqual(
            self.client.get("/admin/settings/", {"section": "nothing"}).status_code, 404
        )

    def cards(self, page):
        return dict(page.context["example"]["cards"])

    def test_price_example_shows_the_typed_value_without_saving(self):
        versions = BusinessSettingsVersion.objects.count()
        active = get_active_business_settings()
        pricing = {
            "action": "pricing",
            "expected_version": active.version,
            "commission_percent": "10",
            "global_floor_eur": "8",
            "weight_rate_eur": "2.50",
            "volumetric_divisor": "6000",
            "recommendation_multiplier_percent": "120",
            "preview": "1",
        }
        for section, data, total in (
            ("pricing", pricing, ("Sender pays", "€33.00")),
            (
                "boost",
                {
                    "action": "boost_economics", "boost_commission_percent": "10",
                    "expected_version": active.version, "preview": "1",
                },
                ("Sender adds", "€11.00"),
            ),
            (
                "rate",
                # Over 10%: the second check is asked for when saving, not for the example.
                {
                    "action": "fx", "eur_dzd_rate": "400",
                    "expected_version": active.version, "preview": "1",
                },
                None,
            ),
        ):
            self.assertIsNone(self.cards(self.section(section))["After you save"])
            page = self.client.post(f"/admin/settings/?section={section}", data)
            self.assertEqual(page.status_code, 200)
            after = self.cards(page)["After you save"]
            if total:
                self.assertEqual(after["total"], total)
            else:
                sender = calculate_offer_economics(3_000, active)["sender_total_minor"]
                self.assertEqual(after["total"], ("Charged in dinars", f"{sender * 4:,} DZD"))
            self.assertNotContains(page, "This field is required.")
        self.assertEqual(BusinessSettingsVersion.objects.count(), versions)
        refused = self.client.post(
            "/admin/settings/?section=boost",
            {"action": "boost_economics", "boost_commission_percent": "101", "preview": "1"},
        )
        self.assertIsNone(self.cards(refused)["After you save"])
        self.assertIn("boost_commission_percent", refused.context["boost_form"].errors)

    def test_save_returns_to_its_page_and_lists_the_version_with_who_and_why(self):
        active = get_active_business_settings()
        response = self.client.post(
            "/admin/settings/",
            {
                "action": "boost_economics",
                "expected_version": active.version,
                "boost_commission_percent": "12.5",
                "reason": "Winter boost offer",
                "confirm": "on",
            },
        )
        self.assertEqual(response.status_code, 302)
        self.assertEqual(response.url, "/admin/settings/?section=boost")
        was = percent_label(active.policy["boost"]["commission_rate_bps"])
        for section in ("boost", "pricing"):
            row = self.section(section).context["versions"][0]
            self.assertEqual(row["version"], active.version + 1)
            self.assertTrue(row["in_use"])
            self.assertEqual(row["changes"], [f"Boost fee {was} to 12.5%"])
            self.assertEqual(row["who"], self.owner.email)
            self.assertEqual(row["reason"], "Winter boost offer")
        # Another subject's page does not list it.
        for row in self.section("retention").context["versions"]:
            self.assertNotEqual(row["version"], active.version + 1)

        viewer = self.viewer()
        staff_login(self.client, viewer)
        page = self.section("boost")
        self.assertEqual(page.context["versions"][0]["reason"], "")
        self.assertContains(page, f"Boost fee {was} to 12.5%")
        self.assertNotContains(page, "Winter boost offer")
        self.assertNotContains(page, "<th scope=\"col\">Reason</th>")

    def test_no_form_saves_over_a_version_it_was_not_opened_on(self):
        forms = {
            "pricing": ("pricing", "pricing_form"),
            "boost": ("boost_economics", "boost_form"),
            "rate": ("fx", "fx_form"),
            "providers": ("providers", "provider_form"),
            "payout": ("payout", "payout_form"),
            "marketplace": ("marketplace", "marketplace_form"),
            "retention": ("retention", "retention_form"),
            "helper": ("admin_helper", "helper_form"),
        }
        opened = {}
        for section, (action, name) in forms.items():
            page = self.section("providers" if section == "payout" else section)
            version = get_active_business_settings().version
            self.assertContains(page, f'name="expected_version" value="{version}"')
            initial = {k: v for k, v in page.context[name].initial.items() if v is not False}
            opened[section] = {**initial, "action": action, "reason": "Mine", "confirm": "on"}
        colleague = self.client.post("/admin/settings/", {**opened["payout"], "reason": "Theirs"})
        self.assertEqual(colleague.status_code, 302)
        saved = get_active_business_settings()
        for section, data in opened.items():
            with self.subTest(section=section):
                stale = self.client.post("/admin/settings/", data)
                self.assertContains(stale, "Settings changed. Reload this page")
                self.assertEqual(get_active_business_settings(), saved)
                fresh = self.client.post(
                    "/admin/settings/",
                    {**data, "expected_version": get_active_business_settings().version},
                )
                self.assertEqual(fresh.status_code, 302)
                saved = get_active_business_settings()

    def test_all_rules_reads_in_plain_words_and_keeps_the_stored_names(self):
        page = self.section("all")
        for text in (
            "48 hours",
            "30 minutes",
            "payments.payout.protection_window_seconds",
            "€1.00 to €500.00",
        ):
            self.assertContains(page, text)

    def test_invalid_change_keeps_errors_and_requires_confirmation(self):
        page = self.client.post(
            "/admin/settings/",
            {"action": "payout", "manual_eur_enabled": "on", "reason": "Review"},
        )
        self.assertEqual(page.status_code, 200)
        self.assertIn("confirm", page.context["payout_form"].errors)
        self.assertContains(page, "This field is required.")

    def viewer(self):
        viewer = get_user_model().objects.create_user(
            username="settings-viewer@example.test", email="settings-viewer@example.test", is_staff=True
        )
        group = Group.objects.create(name="settings-viewer")
        app_label, codename = admin_permission("view_settings").split(".")
        group.permissions.add(Permission.objects.get(content_type__app_label=app_label, codename=codename))
        viewer.groups.add(group)
        return viewer

    def test_viewer_cannot_save_settings(self):
        staff_login(self.client, self.viewer())
        page = self.section("providers")
        self.assertContains(page, "Your role can read these settings")
        self.assertNotContains(page, "Save as version")
        self.assertEqual(self.client.post("/admin/settings/", {"action": "payout"}).status_code, 403)
        self.assertEqual(
            self.client.post("/admin/settings/", {"action": "fx", "preview": "1"}).status_code, 403
        )
