from django.test import RequestFactory, TestCase, override_settings
from django.urls import reverse

from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.templatetags.shiptrip_admin import _navigation_sections

from apps.discovery.tests.support import STATIC_STORES

from .test_admin_role_grants import make_user


@override_settings(FINANCE_DASHBOARD_ENABLED=True, STORAGES=STATIC_STORES)
class ConsoleShellTests(TestCase):
    def test_role_navigation_and_access(self):
        expected = {
            AdminRole.OPS: {"Operations", "Support", "Trust & safety", "Administration"},
            AdminRole.SUPPORT: {"Operations", "Support", "People", "Administration"},
            AdminRole.FINANCE: {"Finance", "Operations", "Support", "Administration"},
            AdminRole.TRUST: {"Trust & safety", "Operations", "Support", "People", "Administration"},
            AdminRole.SUPER_ADMIN: {
                "Operations",
                "Support",
                "Trust & safety",
                "People",
                "Finance",
                "Administration",
            },
        }
        for role, groups in expected.items():
            with self.subTest(role=role):
                user = make_user(f"{role}@example.test")
                assign_admin_roles(
                    user, [role], elevate_super_admin=role == AdminRole.SUPER_ADMIN
                )
                request = RequestFactory().get("/")
                request.user = user
                sections = {
                    section["label"]: section["items"]
                    for section in _navigation_sections(request)
                }
                self.assertEqual(set(sections) - {"Overview"}, groups)
                labels = {
                    item["label"] for items in sections.values() for item in items
                }
                self.assertEqual(
                    "Paid parcels awaiting approval" in labels,
                    role in (AdminRole.OPS, AdminRole.SUPER_ADMIN),
                )
                self.assertEqual(
                    "Users" in labels,
                    role in (AdminRole.SUPPORT, AdminRole.TRUST, AdminRole.SUPER_ADMIN),
                )
                self.assertEqual(
                    "Technical records" in labels, role == AdminRole.SUPER_ADMIN
                )
                self.assertIn("Work emails", labels)
                staff_login(self.client, user)
                response = self.client.get(reverse("admin_console:overview"))
                self.assertEqual(response.status_code, 200)
                self.assertContains(response, 'class="st-console-header"')
                self.assertContains(response, 'name="q"')
                self.assertContains(response, "Sign out")

    def test_paid_queue_is_filtered_and_active_in_trust(self):
        user = make_user("ops@example.test")
        assign_admin_roles(user, [AdminRole.OPS])
        staff_login(self.client, user)
        url = reverse("admin_console:requests")
        response = self.client.get(url, {"status": "pending_approval"})
        self.assertEqual(response.status_code, 200)
        self.assertContains(
            response, f'href="{url}?status=pending_approval" aria-current="page"'
        )
        self.assertContains(response, '<details class="st-nav-group" open><summary>')

    def test_finance_flag_and_unauthenticated_shell(self):
        user = make_user("finance@example.test")
        assign_admin_roles(user, [AdminRole.FINANCE])
        request = RequestFactory().get("/")
        request.user = user
        with override_settings(FINANCE_DASHBOARD_ENABLED=False):
            labels = {
                item["label"]
                for section in _navigation_sections(request)
                for item in section["items"]
            }
            self.assertNotIn("Reconciliation", labels)
            self.assertIn("Ledger", labels)
        response = self.client.get(reverse("admin:login"))
        self.assertNotContains(response, 'class="st-console-header"')
