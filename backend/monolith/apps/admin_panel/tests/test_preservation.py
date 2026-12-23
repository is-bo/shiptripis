"""Preservation orders are staff decisions on the entire linked case."""

from unittest.mock import patch

import pytest
from django.core.cache import cache
from django.core.exceptions import PermissionDenied
from django.test import TestCase, override_settings
from django.urls import reverse

from apps.admin_helper.tests.test_l15_keys import PAGES
from apps.admin_helper.tests.world import build_world, make_staff
from apps.admin_panel import staff_actions
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.models import RetentionHold

pytestmark = pytest.mark.usefixtures("simulated_stripe")


@override_settings(**PAGES)
class PreservationTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        cls.world = build_world(prefix="preservation")
        cls.owner = make_staff("orders@example.test", AdminRole.SUPER_ADMIN)

    def setUp(self):
        cache.clear()
        staff_login(self.client, self.owner)
        self.member = self.world.sender
        self.place = reverse("admin_console:preservation-place", args=[self.member.pk])

    def lift(self, order, member=None):
        return reverse("admin_console:preservation-lift", args=[(member or self.member).pk, order.pk])

    def test_place_and_lift_are_audited_and_visible_on_member_and_case_pages(self):
        assert self.client.get(self.place).status_code == 405
        self.client.post(self.place, {"reference": "R9", "reason": " "})
        self.client.post(self.place, {"reference": " ", "reason": "Court order"})
        assert not RetentionHold.objects.exists()
        data = {"reference": "R9", "reason": " Court order "}
        self.client.post(self.place, data)
        self.client.post(self.place, data)
        order = RetentionHold.objects.get()
        audit = AdminAuditLog.objects.get(action="preservation.placed")
        assert audit.actor == self.owner and audit.target_id == str(self.member.pk)
        assert audit.reason == "Court order" and audit.reference == "R9"
        assert audit.before == {"order_id": order.pk, "active": False}
        assert audit.after == {"order_id": order.pk, "active": True}
        for page, obj in (
            ("user", self.member), ("deal", self.world.deal),
            ("dispute", self.world.dispute), ("problem", self.world.problem),
        ):
            response = self.client.get(reverse("admin_console:" + page + "-detail", args=[obj.pk]))
            self.assertContains(response, "A preservation order is active")
            self.assertContains(response, "R9")
        self.client.post(self.lift(order), {"reason": "  "})
        self.client.post(self.lift(order, self.world.traveler), {"reason": "Wrong member"})
        order.refresh_from_db()
        assert order.released_at is None
        for _ in range(2):
            self.client.post(self.lift(order), {"reason": "Order withdrawn"})
        order.refresh_from_db()
        assert order.released_at
        release = AdminAuditLog.objects.get(action="preservation.lifted")
        assert release.before == audit.after and release.after == audit.before
        assert release.reason == "Order withdrawn"
        page = self.client.get(reverse("admin_console:user-detail", args=[self.member.pk]))
        self.assertNotContains(page, "A preservation order is active")

    def test_fresh_authority_and_both_parties_are_checked_for_both_actions(self):
        order = RetentionHold.objects.create(user=self.member, reference="R8")
        support = make_staff("helper@example.test", AdminRole.SUPPORT)
        staff_login(self.client, support)
        for url in (self.place, self.lift(order)):
            assert self.client.post(url, {"reference": "R9", "reason": "Test"}).status_code == 403
        for actor in (self.member, self.world.traveler):
            actor.is_staff = True
            actor.save(update_fields=["is_staff"])
            assign_admin_roles(actor, [AdminRole.SUPER_ADMIN])
        for actor in (self.member, self.world.traveler, support):
            for target in (None, order.pk):
                with self.assertRaises(PermissionDenied):
                    staff_actions.change_preservation_order(
                        actor=actor, user_id=self.member.pk, reason="Review", reference="R9", lift_id=target
                    )
        assert RetentionHold.objects.get().released_at is None
        assert not AdminAuditLog.objects.filter(action__startswith="preservation.").exists()

    def test_helper_can_explain_but_cannot_place_or_release_orders(self):
        from apps.admin_helper import actions, tasks

        task = next(task for task in tasks.TASKS if task.code == "preservation_orders")
        assert task.permission == ("manage_users",)
        for route in ("preservation-place", "preservation-lift"):
            assert route in task.covers and route in actions.NEVER
            assert route not in actions.CONSOLE_POSTS

    def test_decision_rolls_back_if_audit_fails(self):
        with patch.object(staff_actions, "record_admin_action", side_effect=RuntimeError):
            with self.assertRaises(RuntimeError):
                staff_actions.change_preservation_order(
                    actor=self.owner, user_id=self.member.pk, reason="Received", reference="R9"
                )
        assert not RetentionHold.objects.exists()
