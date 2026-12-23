from types import SimpleNamespace

from django.test import RequestFactory, TestCase, override_settings
from django.urls import reverse

from apps.admin_panel import console_menu
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login

from apps.discovery.tests.support import STATIC_STORES
from apps.support.hours import ZONE

from .test_admin_role_grants import make_user


@override_settings(FINANCE_DASHBOARD_ENABLED=True, STORAGES=STATIC_STORES)
class ConsoleShellTests(TestCase):
    def menu_for(self, user, administration=False):
        """``{heading: {line labels}}`` as this person gets it."""

        request = RequestFactory().get("/")
        request.user = user
        request.resolver_match = SimpleNamespace(
            url_name="staff-alerts" if administration else "overview"
        )
        menu = console_menu.menu(request)
        self.assertEqual(menu["in_administration"], administration)
        return {
            section["heading"]: {item["label"] for item in section["items"]}
            for section in menu["sections"]
        }

    def test_role_navigation_and_access(self):
        expected = {
            AdminRole.OPS: {"Operations", "Support", "Trust & safety"},
            AdminRole.SUPPORT: {"Operations", "Support"},
            AdminRole.FINANCE: {"Finance", "Operations", "Support"},
            AdminRole.TRUST: {"Trust & safety", "Operations", "Support"},
            AdminRole.SUPER_ADMIN: {"Operations", "Support", "Trust & safety", "Finance"},
        }
        for role, groups in expected.items():
            with self.subTest(role=role):
                user = make_user(f"{role}@example.test")
                assign_admin_roles(
                    user, [role], elevate_super_admin=role == AdminRole.SUPER_ADMIN
                )
                daily = self.menu_for(user)
                administration = self.menu_for(user, administration=True)
                self.assertEqual(set(daily) - {""}, groups)
                labels = set().union(*daily.values(), *administration.values())
                self.assertIn("Overview", labels)
                self.assertEqual(
                    "Parcel approvals" in labels,
                    role in (AdminRole.OPS, AdminRole.SUPER_ADMIN),
                )
                self.assertEqual(
                    "People" in labels,
                    role in (AdminRole.SUPPORT, AdminRole.TRUST, AdminRole.SUPER_ADMIN),
                )
                self.assertEqual(
                    "Technical records" in labels, role == AdminRole.SUPER_ADMIN
                )
                self.assertIn("Work emails", labels)
                staff_login(self.client, user)
                response = self.client.get(reverse("admin_console:overview"))
                self.assertEqual(response.status_code, 200)
                self.assertContains(response, 'aria-label="Main"')
                self.assertContains(response, 'name="q"')
                self.assertContains(response, "Sign out")
                self.assertContains(response, ">Administration<")

    def test_every_console_page_belongs_to_one_menu_line(self):
        """A record that lights no line leaves the person lost; two lines confuse them."""

        from apps.admin_panel.console_urls import urlpatterns

        lines = {}
        for _heading, group in (*console_menu.MENU, *console_menu.ADMINISTRATION):
            for line in group:
                for page in line.pages:
                    for name in {page.route, *page.routes}:
                        lines.setdefault(name, set()).add(line.label)
        # A search, a post that returns to its record, and data for the finance page.
        outside = {"search", "note-add", "finance-control-plane"} | {
            pattern.name for pattern in urlpatterns if pattern.name.startswith("two-step")
        }
        missing = {pattern.name for pattern in urlpatterns} - set(lines) - outside
        self.assertEqual(missing, set())
        self.assertEqual(
            {name for name, found in lines.items() if len(found) > 1}, {"requests"}
        )

    def test_times_are_algeria_time(self):
        user = make_user("clock@example.test")
        assign_admin_roles(user, [AdminRole.OPS])
        staff_login(self.client, user)
        response = self.client.get(reverse("admin_console:overview"))
        now = response.context["now"]
        self.assertContains(response, f"Checked at {now.astimezone(ZONE):%H:%M}")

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
        self.assertNotContains(response, f'href="{url}" aria-current="page"')

    def test_finance_flag_and_unauthenticated_shell(self):
        user = make_user("finance@example.test")
        assign_admin_roles(user, [AdminRole.FINANCE])
        with override_settings(FINANCE_DASHBOARD_ENABLED=False):
            finance = self.menu_for(user)["Finance"]
        self.assertNotIn("Finance overview", finance)
        self.assertIn("Accounting", finance)
        self.assertIn("Finance overview", self.menu_for(user)["Finance"])
        response = self.client.get(reverse("admin:login"))
        self.assertNotContains(response, 'aria-label="Main"')
