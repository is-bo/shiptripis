"""Staff console parcel category catalogue editor tests.

The catalogue rules themselves are tested in `apps.parcels.tests`; these tests
prove the editor enforces its own boundaries: AND permissions refreshed on the
locked staff row, fresh two-step codes, CSRF/POST, stale edits, replay,
immutable key and parent, one level, country blocks, effective approval, proof
and weight rules, inheritance, explicit overrides and audit.
"""

from __future__ import annotations

import re
from datetime import timedelta
from decimal import Decimal
from unittest import mock
from urllib.parse import urlencode
from uuid import uuid4

from django.contrib.auth.models import Group, Permission
from django.db import IntegrityError
from django.test import Client, SimpleTestCase, TestCase, override_settings
from django.urls import reverse
from django.utils import timezone

from apps.accounts.models import User
from apps.admin_helper import actions, tasks
from apps.admin_helper.tests.world import make_staff
from apps.admin_panel.console_catalogue import category_state, state_token
from apps.admin_panel.console_two_step import KEPT_FORM_KEY, KEPT_FORM_SECONDS
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.two_step import FRESH_MINUTES
from apps.finance.tests.factories import make_locality
from apps.locations.models import Country
from apps.parcels.catalogue import (
    category_tree,
    effective_approval,
    effective_prompt,
    effective_weight,
)
from apps.parcels.models import DeliveryRequest, ParcelCategory, ParcelRequest

from .two_step_helpers import staff_login, verify_session

CATALOGUE = reverse("admin_console:catalogue")
NEW = reverse("admin_console:catalogue-new")
STATIC_STORAGES = {
    "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
    "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
}


def edit_url(row: ParcelCategory) -> str:
    return reverse("admin_console:catalogue-edit", args=(row.pk,))


def verify_url(back: str) -> str:
    return f"{reverse('admin_console:two-step-verify')}?{urlencode({'next': back})}"


def row_html(body: str, row: ParcelCategory) -> str:
    """One category's line of the list."""
    return body.split(f'<tr id="st-category-{row.pk}"')[1].split("</tr>")[0]


def section_html(body: str, anchor: str) -> str:
    return body.split(f'id="{anchor}"')[1].split("</section>")[0]


def approval_wire(value) -> str:
    if value is True:
        return "on"
    if value is False:
        return "off"
    return "inherit"


@override_settings(STORAGES=STATIC_STORAGES)
class CatalogueConsoleTests(TestCase):
    def setUp(self):
        self.owner = make_staff("catalogue-owner@example.test", None)
        self.owner_group = self._grant(
            self.owner, "view_settings", "manage_settings"
        )
        self.viewer = make_staff("catalogue-viewer@example.test", None)
        self._grant(self.viewer, "view_settings")
        self.manager_only = make_staff("catalogue-manager@example.test", None)
        self._grant(self.manager_only, "manage_settings")
        Country.objects.create(
            code="FR",
            name="France",
            source="test",
            source_id="fr",
            source_version="test",
        )
        Country.objects.create(
            code="DZ",
            name="Algeria",
            source="test",
            source_id="dz",
            source_version="test",
        )
        Country.objects.create(
            code="IN",
            name="India",
            source="test",
            source_id="in",
            source_version="test",
            active=False,
        )

    def _grant(self, user, *codenames: str) -> Group:
        group = Group.objects.create(name=f"catalogue-{uuid4().hex}")
        group.permissions.add(
            *Permission.objects.filter(
                content_type__app_label="admin_panel", codename__in=codenames
            )
        )
        user.groups.add(group)
        return group

    def open_new(self):
        response = self.client.get(NEW)
        self.assertEqual(response.status_code, 200)
        return response.context["form_nonce"]

    def open_edit(self, row: ParcelCategory):
        response = self.client.get(edit_url(row))
        self.assertEqual(response.status_code, 200)
        return response.context["form_nonce"], response.context["expected_state"]

    def edit_payload(self, row: ParcelCategory, nonce: str, expected: str, **overrides):
        data = {
            "action": "update",
            "form_nonce": nonce,
            "expected_state": expected,
            "label_en": row.label_en,
            "label_fr": row.label_fr,
            "label_ar": row.label_ar,
            "icon": row.icon,
            "sort_order": str(row.sort_order),
            "blocked_destination_countries": list(
                row.blocked_destination_countries or []
            ),
            "requires_approval": approval_wire(row.requires_approval),
            "proof_mode": row.proof_mode,
            "proof_prompt_en": row.proof_prompt_en,
            "proof_prompt_fr": row.proof_prompt_fr,
            "proof_prompt_ar": row.proof_prompt_ar,
            "weight_mode": row.weight_mode,
            "default_weight_kg": (
                "" if row.default_weight_kg is None else f"{row.default_weight_kg:.2f}"
            ),
            "reason": "Approved catalogue change",
        }
        if row.active:
            data["active"] = "on"
        for key, value in overrides.items():
            if value is None:
                data.pop(key, None)
            else:
                data[key] = value
        return data

    def create_payload(self, nonce: str, **overrides):
        data = {
            "action": "create",
            "form_nonce": nonce,
            "key": "fragile_goods",
            "label_en": "Fragile goods",
            "label_fr": "Objets fragiles",
            "label_ar": "أغراض هشة",
            "icon": "category",
            "sort_order": "15",
            "requires_approval": "off",
            "proof_mode": "inherit",
            "weight_mode": "inherit",
            "reason": "Owner asked for a new category",
        }
        for key, value in overrides.items():
            if value is None:
                data.pop(key, None)
            else:
                data[key] = value
        return data

    # --- access and permissions -------------------------------------------

    def test_read_needs_view_settings_and_write_needs_both_permissions(self):
        staff_login(self.client, self.viewer)
        page = self.client.get(CATALOGUE)
        self.assertEqual(page.status_code, 200)
        self.assertEqual(page.content.decode().count("Add a category"), 0)
        self.assertTrue(self.client.get(NEW).status_code == 403)
        nonce = self.client.session.get("catalogue_form_nonces")
        self.assertIsNone(nonce)
        refused = self.client.post(NEW, self.create_payload("x" * 32))
        self.assertEqual(refused.status_code, 403)
        self.assertFalse(ParcelCategory.objects.filter(key="fragile_goods").exists())
        self.assertEqual(AdminAuditLog.objects.count(), 0)

        staff_login(self.client, self.manager_only)
        self.assertEqual(self.client.get(CATALOGUE).status_code, 403)
        self.assertEqual(self.client.get(NEW).status_code, 403)
        self.assertEqual(
            self.client.post(NEW, self.create_payload("x" * 32)).status_code, 403
        )

        staff_login(self.client, self.owner)
        page = self.client.get(CATALOGUE)
        self.assertEqual(page.status_code, 200)
        self.assertIn("Add a category", page.content.decode())
        settings_page = self.client.get(reverse("admin_console:settings"))
        self.assertIn(CATALOGUE, settings_page.content.decode())

    def test_role_downgrade_after_session_is_refused_inside_the_write(self):
        row = ParcelCategory.objects.get(key="documents")
        staff_login(self.client, self.owner)
        nonce, expected = self.open_edit(row)
        permission = Permission.objects.get(
            content_type__app_label="admin_panel", codename="manage_settings"
        )
        self.owner_group.permissions.remove(permission)
        response = self.client.post(
            edit_url(row),
            self.edit_payload(row, nonce, expected, label_en="Blocked edit"),
        )
        self.assertEqual(response.status_code, 403)
        row.refresh_from_db()
        self.assertEqual(row.label_en, "Documents")
        self.assertEqual(AdminAuditLog.objects.count(), 0)

    # --- fresh two-step ---------------------------------------------------

    def expire_code(self):
        stale_at = timezone.now() - timedelta(minutes=FRESH_MINUTES + 1)
        verify_session(self.client, self.owner, at=stale_at)

    def typed_back(self, page, action):
        """What pressing save on the form shown by ``page`` would send."""
        form = page.context["form"]
        data = {"action": action, "form_nonce": page.context["form_nonce"]}
        if page.context["expected_state"]:
            data["expected_state"] = page.context["expected_state"]
        for name in form.fields:
            value = form[name].value()
            if value not in (None, False):
                data[name] = "on" if value is True else value
        return data

    def test_write_needs_a_fresh_two_step_code(self):
        staff_login(self.client, self.owner)
        nonce = self.open_new()
        self.expire_code()
        response = self.client.post(NEW, self.create_payload(nonce))
        self.assertEqual(response.status_code, 302)
        self.assertIn("two-step/verify", response.url)
        self.assertFalse(ParcelCategory.objects.filter(key="fragile_goods").exists())
        self.assertEqual(AdminAuditLog.objects.count(), 0)

        staff_login(self.client, self.owner)
        nonce = self.open_new()
        response = self.client.post(NEW, self.create_payload(nonce))
        self.assertEqual(response.status_code, 302)
        self.assertTrue(ParcelCategory.objects.filter(key="fragile_goods").exists())
        self.assertEqual(AdminAuditLog.objects.count(), 1)

    def test_opening_a_write_form_asks_for_a_code_first(self):
        row = ParcelCategory.objects.get(key="documents")
        staff_login(self.client, self.owner)
        self.expire_code()
        for url in (NEW, edit_url(row)):
            response = self.client.get(url)
            self.assertRedirects(
                response, verify_url(url), fetch_redirect_response=False
            )
        self.assertIsNone(self.client.session.get("catalogue_form_nonces"))
        self.assertIsNone(self.client.session.get(KEPT_FORM_KEY))
        self.assertEqual(AdminAuditLog.objects.count(), 0)

        staff_login(self.client, self.owner)
        self.assertEqual(self.client.get(NEW).status_code, 200)
        self.assertEqual(self.client.get(edit_url(row)).status_code, 200)

        # Without the permission it is a refusal, never a code question.
        for staff in (self.viewer, self.manager_only):
            self.client.force_login(staff)
            verify_session(
                self.client, staff, at=timezone.now() - timedelta(hours=1)
            )
            self.assertEqual(self.client.get(NEW).status_code, 403)
            self.assertEqual(self.client.get(edit_url(row)).status_code, 403)

    def test_code_running_out_keeps_a_new_category_and_saves_it_once(self):
        parent = ParcelCategory.objects.get(key="clothing")
        staff_login(self.client, self.owner)
        typed = self.create_payload(
            self.open_new(),
            parent=str(parent.pk),
            icon="spa",
            sort_order="7",
            blocked_destination_countries=["DZ", "FR"],
            active="on",
            requires_approval="on",
            proof_mode="required",
            proof_prompt_en="Show the receipt.",
            proof_prompt_fr="Montrez le reçu.",
            proof_prompt_ar="أظهر الإيصال.",
            weight_mode="envelope",
            default_weight_kg="0.25",
        )
        self.expire_code()
        refused = self.client.post(NEW, {**typed, "csrfmiddlewaretoken": "c" * 64})
        self.assertRedirects(refused, verify_url(NEW), fetch_redirect_response=False)
        self.assertFalse(ParcelCategory.objects.filter(key="fragile_goods").exists())
        self.assertEqual(AdminAuditLog.objects.count(), 0)
        # Only the form's own fields: no CSRF token, form token or action.
        self.assertEqual(
            set(self.client.session[KEPT_FORM_KEY]["fields"]),
            set(typed) - {"action", "form_nonce"},
        )

        verify_session(self.client, self.owner)
        page = self.client.get(NEW)
        self.assertContains(page, "What you typed was kept. Check it, then save.")
        self.assertContains(page, 'value="fragile_goods"')
        self.assertContains(page, "Montrez le reçu.")
        back = self.typed_back(page, "create")
        self.assertNotEqual(back["form_nonce"], typed["form_nonce"])
        self.assertEqual({**back, "form_nonce": typed["form_nonce"]}, typed)
        # Showing the form again submits nothing.
        self.assertFalse(ParcelCategory.objects.filter(key="fragile_goods").exists())

        self.assertEqual(self.client.post(NEW, back).status_code, 302)
        row = ParcelCategory.objects.get(key="fragile_goods")
        self.assertEqual((row.parent, row.sort_order, row.active), (parent, 7, True))
        self.assertEqual(row.blocked_destination_countries, ["DZ", "FR"])
        self.assertEqual(row.default_weight_kg, Decimal("0.25"))
        self.assertEqual(AdminAuditLog.objects.count(), 1)

    def test_code_running_out_keeps_an_edit_with_its_switches(self):
        row = ParcelCategory.objects.get(key="documents")
        ParcelCategory.objects.filter(pk=row.pk).update(
            active=True, requires_approval=False
        )
        row.refresh_from_db()
        staff_login(self.client, self.owner)
        nonce, expected = self.open_edit(row)
        self.expire_code()
        # A browser sends the hidden "off" before a ticked approval switch.
        typed = self.edit_payload(
            row,
            nonce,
            expected,
            label_en="Papers",
            active=None,
            requires_approval=["off", "on"],
            reason="Typed before the code ran out",
        )
        refused = self.client.post(edit_url(row), typed)
        self.assertRedirects(
            refused, verify_url(edit_url(row)), fetch_redirect_response=False
        )
        row.refresh_from_db()
        self.assertEqual(row.label_en, "Documents")

        verify_session(self.client, self.owner)
        page = self.client.get(edit_url(row))
        form = page.context["form"]
        self.assertEqual(form["label_en"].value(), "Papers")
        self.assertIs(form["active"].value(), False)
        self.assertEqual(form["requires_approval"].value(), "on")
        self.assertEqual(form["reason"].value(), "Typed before the code ran out")
        self.assertEqual(page.context["expected_state"], expected)

        saved = self.client.post(edit_url(row), self.typed_back(page, "update"))
        self.assertEqual(saved.status_code, 302)
        row.refresh_from_db()
        self.assertEqual(
            (row.label_en, row.active, row.requires_approval), ("Papers", False, True)
        )
        self.assertEqual(AdminAuditLog.objects.count(), 1)

    def test_kept_edit_is_still_stale_when_someone_else_changed_the_category(self):
        row = ParcelCategory.objects.get(key="documents")
        staff_login(self.client, self.owner)
        nonce, expected = self.open_edit(row)
        self.expire_code()
        self.client.post(
            edit_url(row),
            self.edit_payload(row, nonce, expected, label_en="Mine"),
        )
        ParcelCategory.objects.filter(pk=row.pk).update(label_en="Theirs")

        verify_session(self.client, self.owner)
        page = self.client.get(edit_url(row))
        self.assertEqual(page.context["expected_state"], expected)
        response = self.client.post(
            edit_url(row), self.typed_back(page, "update"), follow=True
        )
        self.assertContains(response, "changed since the form was opened")
        row.refresh_from_db()
        self.assertEqual(row.label_en, "Theirs")
        self.assertEqual(AdminAuditLog.objects.count(), 0)

    def test_kept_values_come_back_once_to_the_same_page_session_and_hour(self):
        row = ParcelCategory.objects.get(key="documents")
        other_row = ParcelCategory.objects.get(key="clothing")

        def keep():
            staff_login(self.client, self.owner)
            nonce, expected = self.open_edit(row)
            self.expire_code()
            self.client.post(
                edit_url(row),
                self.edit_payload(row, nonce, expected, label_en="Kept label"),
            )
            verify_session(self.client, self.owner)

        def shown(url, client=None):
            return (client or self.client).get(url).context["form"]

        keep()
        self.assertFalse(shown(NEW).is_bound)
        self.assertFalse(shown(edit_url(other_row)).is_bound)
        elsewhere = Client()
        staff_login(elsewhere, self.owner)
        self.assertFalse(shown(edit_url(row), elsewhere).is_bound)
        self.assertEqual(shown(edit_url(row))["label_en"].value(), "Kept label")
        self.assertFalse(shown(edit_url(row)).is_bound)

        keep()
        session = self.client.session
        session[KEPT_FORM_KEY]["at"] -= KEPT_FORM_SECONDS + 1
        session.save()
        self.assertFalse(shown(edit_url(row)).is_bound)

        keep()
        colleague = make_staff("catalogue-colleague@example.test", None)
        self._grant(colleague, "view_settings", "manage_settings")
        staff_login(self.client, colleague)
        self.assertFalse(shown(edit_url(row)).is_bound)

        # The stored owner is checked too, not only Django's session reset.
        keep()
        session = self.client.session
        session[KEPT_FORM_KEY]["user"] = colleague.pk
        session.save()
        self.assertFalse(shown(edit_url(row)).is_bound)

    # --- list and availability -------------------------------------------

    def test_editor_navigation_and_switches_preserve_default_off(self):
        staff_login(self.client, self.owner)
        page = self.client.get(NEW)
        self.assertEqual(page.status_code, 200)
        self.assertFalse(page.context["form"]["active"].value())
        for section in ("place", "names", "availability", "approval", "proof", "weight", "save"):
            self.assertContains(page, f'href="#st-cat-{section}"')
            self.assertContains(page, f'id="st-cat-{section}"')
        self.assertContains(page, 'role="switch"', count=1)
        self.assertContains(page, "Where the group is blocked, it is blocked too")

    def test_list_shows_ordered_parents_children_disabled_and_arabic(self):
        ParcelCategory.objects.filter(key="clothing").update(active=False)
        ParcelCategory.objects.filter(key="shoes").update(
            blocked_destination_countries=["FR"]
        )
        staff_login(self.client, self.viewer)
        body = self.client.get(CATALOGUE).content.decode()
        self.assertIn("الملابس", body)
        self.assertIn('dir="rtl"', body)
        self.assertIn("clothes", body)
        self.assertIn("Shoes", body)
        self.assertIn("shoes", body)
        self.assertIn("Off", body)
        self.assertIn("Not to France", body)
        # Parent before its children, children before the next root.
        table = body.split("</table>")[0]
        positions = [
            table.index(f"<b>{name}</b>")
            for name in ("Documents", "Clothing", "Clothes", "Shoes", "Electronics")
        ]
        self.assertEqual(positions, sorted(positions))
        self.assertIn('<div class="adm-kid">', body)

    # --- add, edit, flags, audit -----------------------------------------

    def test_add_category_with_localization_flags_and_audit(self):
        staff_login(self.client, self.owner)
        nonce = self.open_new()
        response = self.client.post(
            NEW,
            self.create_payload(
                nonce,
                blocked_destination_countries=["FR"],
                active="on",
                requires_approval="on",
            ),
        )
        self.assertEqual(response.status_code, 302)
        row = ParcelCategory.objects.get(key="fragile_goods")
        self.assertEqual(
            (row.label_en, row.label_fr, row.label_ar),
            ("Fragile goods", "Objets fragiles", "أغراض هشة"),
        )
        self.assertEqual(
            (row.icon, row.sort_order, row.active, row.requires_approval),
            ("category", 15, True, True),
        )
        self.assertEqual(
            (row.proof_mode, row.weight_mode, row.default_weight_kg),
            ("inherit", "inherit", None),
        )
        self.assertEqual(row.blocked_destination_countries, ["FR"])
        audit = AdminAuditLog.objects.get(action="parcel_category.created")
        self.assertEqual(audit.actor, self.owner)
        self.assertEqual(audit.target_type, "parcels.parcelcategory")
        self.assertEqual(audit.target_id, str(row.pk))
        self.assertEqual(audit.before, {})
        self.assertEqual(audit.reason, "Owner asked for a new category")
        self.assertEqual(audit.after["key"], "fragile_goods")
        self.assertEqual(audit.after["label_ar"], "أغراض هشة")
        self.assertTrue(audit.after["active"])
        self.assertTrue(audit.after["requires_approval"])
        self.assertEqual(audit.after["proof_mode"], "inherit")
        self.assertEqual(audit.after["weight_mode"], "inherit")
        self.assertIsNone(audit.after["default_weight_kg"])

        # New categories start inactive; omitting the switch saves it off.
        nonce = self.open_new()
        response = self.client.post(
            NEW, self.create_payload(nonce, key="plain_item", active=None)
        )
        self.assertEqual(response.status_code, 302)
        plain = ParcelCategory.objects.get(key="plain_item")
        self.assertEqual((plain.active, plain.requires_approval), (False, False))
        page = self.client.get(CATALOGUE).content.decode()
        self.assertIn("fragile_goods", page)
        self.assertIn("Staff approve", row_html(page, row))

    def test_new_form_starts_inactive_until_the_operator_enables_it(self):
        staff_login(self.client, self.owner)
        page = self.client.get(NEW)
        self.assertEqual(page.status_code, 200)
        form = page.context["form"]
        self.assertFalse(form.initial.get("active", False))
        self.assertNotIn("checked", str(form["active"]))
        response = self.client.post(
            NEW, self.create_payload(page.context["form_nonce"])
        )
        self.assertEqual(response.status_code, 302)
        row = ParcelCategory.objects.get(key="fragile_goods")
        self.assertFalse(row.active)
        audit = AdminAuditLog.objects.get(action="parcel_category.created")
        self.assertFalse(audit.after["active"])

    def test_edit_reorder_labels_and_both_flags_writes_one_audit(self):
        row = ParcelCategory.objects.get(key="documents")
        staff_login(self.client, self.owner)
        nonce, expected = self.open_edit(row)
        response = self.client.post(
            edit_url(row),
            self.edit_payload(
                row,
                nonce,
                expected,
                label_en="Papers",
                label_fr="Papiers",
                label_ar="أوراق",
                sort_order="5",
                active=None,
                requires_approval="on",
                reason="Reorder and relabel",
            ),
        )
        self.assertEqual(response.status_code, 302)
        row.refresh_from_db()
        self.assertEqual(
            (row.label_en, row.label_fr, row.label_ar, row.sort_order),
            ("Papers", "Papiers", "أوراق", 5),
        )
        self.assertEqual((row.active, row.requires_approval), (False, True))
        audit = AdminAuditLog.objects.get(action="parcel_category.updated")
        self.assertEqual(audit.actor, self.owner)
        self.assertEqual(audit.reason, "Reorder and relabel")
        self.assertEqual(audit.before["label_en"], "Documents")
        self.assertEqual(
            (audit.before["active"], audit.before["requires_approval"]), (True, False)
        )
        self.assertEqual(
            (audit.after["active"], audit.after["requires_approval"]), (False, True)
        )
        staff_login(self.client, self.viewer)
        body = self.client.get(CATALOGUE).content.decode()
        self.assertLess(body.index("Papers"), body.index("Clothing"))

    def test_invalid_and_noop_edits_change_nothing_and_write_no_audit(self):
        row = ParcelCategory.objects.get(key="documents")
        staff_login(self.client, self.owner)
        nonce, expected = self.open_edit(row)
        # No-op: identical values, only the reason is new.
        response = self.client.post(edit_url(row), self.edit_payload(row, nonce, expected))
        self.assertEqual(response.status_code, 302)
        self.assertEqual(AdminAuditLog.objects.count(), 0)

        for overrides in (
            {"label_ar": "   "},
            {"label_en": ""},
            {"icon": "not a safe token"},
            {"sort_order": ""},
            {"reason": "   "},
        ):
            nonce, expected = self.open_edit(row)
            response = self.client.post(
                edit_url(row),
                self.edit_payload(row, nonce, expected, **overrides),
            )
            self.assertEqual(response.status_code, 200)
            self.assertEqual(AdminAuditLog.objects.count(), 0)
        row.refresh_from_db()
        self.assertEqual(row.label_en, "Documents")

        # Unknown explicit action changes nothing.
        nonce, expected = self.open_edit(row)
        response = self.client.post(
            edit_url(row),
            self.edit_payload(
                row, nonce, expected, action="delete", label_en="Should not save"
            ),
        )
        self.assertEqual(response.status_code, 302)
        row.refresh_from_db()
        self.assertEqual(row.label_en, "Documents")
        self.assertEqual(AdminAuditLog.objects.count(), 0)

    def test_edit_integrity_error_without_key_field_returns_form_error(self):
        row = ParcelCategory.objects.get(key="documents")
        staff_login(self.client, self.owner)
        nonce, expected = self.open_edit(row)
        with mock.patch.object(
            ParcelCategory, "save", side_effect=IntegrityError("conflict")
        ):
            response = self.client.post(
                edit_url(row),
                self.edit_payload(row, nonce, expected, label_en="Conflicting"),
            )
        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.context["form"].non_field_errors())
        self.assertIn(
            "conflicts with an existing category", response.content.decode()
        )
        row.refresh_from_db()
        self.assertEqual(row.label_en, "Documents")
        self.assertEqual(AdminAuditLog.objects.count(), 0)

    # --- stale, replay, duplicate ----------------------------------------

    def test_stale_edit_and_replayed_post_are_refused(self):
        row = ParcelCategory.objects.get(key="documents")
        staff_login(self.client, self.owner)
        nonce, expected = self.open_edit(row)
        ParcelCategory.objects.filter(pk=row.pk).update(label_fr="Changed elsewhere")
        response = self.client.post(
            edit_url(row),
            self.edit_payload(row, nonce, expected, label_en="Stale write"),
        )
        self.assertEqual(response.status_code, 302)
        row.refresh_from_db()
        self.assertEqual((row.label_en, row.label_fr), ("Documents", "Changed elsewhere"))
        self.assertEqual(AdminAuditLog.objects.count(), 0)

        nonce, expected = self.open_edit(row)
        payload = self.edit_payload(row, nonce, expected, label_en="Replayed rate")
        self.assertEqual(self.client.post(edit_url(row), payload).status_code, 302)
        self.assertEqual(AdminAuditLog.objects.count(), 1)
        self.assertEqual(self.client.post(edit_url(row), payload).status_code, 302)
        row.refresh_from_db()
        self.assertEqual(row.label_en, "Replayed rate")
        self.assertEqual(AdminAuditLog.objects.count(), 1)

    def test_child_edit_is_stale_when_parent_rules_changed_since_opening(self):
        root = ParcelCategory.objects.get(key="clothing")
        child = ParcelCategory.objects.get(key="clothes")
        staff_login(self.client, self.owner)
        nonce, expected = self.open_edit(child)
        ParcelCategory.objects.filter(pk=root.pk).update(requires_approval=True)
        response = self.client.post(
            edit_url(child),
            self.edit_payload(child, nonce, expected, label_en="Stale child"),
        )
        self.assertEqual(response.status_code, 302)
        child.refresh_from_db()
        self.assertEqual(child.label_en, "Clothes")
        self.assertEqual(AdminAuditLog.objects.count(), 0)

        # Reopening after the parent change starts from the new rules.
        nonce, expected = self.open_edit(child)
        response = self.client.post(
            edit_url(child),
            self.edit_payload(child, nonce, expected, label_en="Fresh child"),
        )
        self.assertEqual(response.status_code, 302)
        child.refresh_from_db()
        self.assertEqual(child.label_en, "Fresh child")
        self.assertEqual(AdminAuditLog.objects.count(), 1)

    def test_duplicate_key_replay_and_bad_key_are_refused(self):
        staff_login(self.client, self.owner)
        nonce = self.open_new()
        response = self.client.post(NEW, self.create_payload(nonce, key="documents"))
        self.assertEqual(response.status_code, 200)
        self.assertEqual(ParcelCategory.objects.filter(key="documents").count(), 1)
        self.assertEqual(AdminAuditLog.objects.count(), 0)

        nonce = self.open_new()
        response = self.client.post(NEW, self.create_payload(nonce, key="Bad Key"))
        self.assertEqual(response.status_code, 200)
        self.assertFalse(ParcelCategory.objects.filter(key="Bad Key").exists())
        self.assertEqual(AdminAuditLog.objects.count(), 0)

        nonce = self.open_new()
        payload = self.create_payload(nonce, key="unique_item")
        self.assertEqual(self.client.post(NEW, payload).status_code, 302)
        self.assertEqual(AdminAuditLog.objects.count(), 1)
        self.assertEqual(self.client.post(NEW, payload).status_code, 302)
        self.assertEqual(ParcelCategory.objects.filter(key="unique_item").count(), 1)
        self.assertEqual(AdminAuditLog.objects.count(), 1)

    # --- parent rules, immutable key and parent, no deletes ---------------

    def test_parent_one_level_and_immutable_key_and_parent(self):
        root = ParcelCategory.objects.get(key="clothing")
        child_root = ParcelCategory.objects.get(key="clothes")
        staff_login(self.client, self.owner)

        nonce = self.open_new()
        response = self.client.post(
            NEW,
            self.create_payload(
                nonce, key="winter_coats", parent=str(root.pk), label_en="Winter coats"
            ),
        )
        self.assertEqual(response.status_code, 302)
        created = ParcelCategory.objects.get(key="winter_coats")
        self.assertEqual(created.parent_id, root.pk)
        self.assertEqual(AdminAuditLog.objects.count(), 1)

        # A parent that is itself a child is refused even if forged.
        nonce = self.open_new()
        response = self.client.post(
            NEW,
            self.create_payload(
                nonce, key="bad_child", parent=str(child_root.pk)
            ),
        )
        self.assertEqual(response.status_code, 200)
        self.assertFalse(ParcelCategory.objects.filter(key="bad_child").exists())

        # Key and parent cannot change through forged fields.
        for overrides in (
            {"key": "other_key"},
            {"parent": str(ParcelCategory.objects.get(key="documents").pk)},
            {"parent": ""},
        ):
            nonce, expected = self.open_edit(created)
            response = self.client.post(
                edit_url(created),
                self.edit_payload(created, nonce, expected, **overrides),
            )
            self.assertEqual(response.status_code, 302)
            created.refresh_from_db()
            self.assertEqual((created.key, created.parent_id), ("winter_coats", root.pk))
            self.assertEqual(AdminAuditLog.objects.count(), 1)

        # A root with children edited normally keeps its key and top-level place.
        nonce, expected = self.open_edit(root)
        response = self.client.post(
            edit_url(root),
            self.edit_payload(root, nonce, expected, label_en="Apparel"),
        )
        self.assertEqual(response.status_code, 302)
        root.refresh_from_db()
        self.assertEqual((root.key, root.parent_id, root.label_en), ("clothing", None, "Apparel"))
        self.assertEqual(AdminAuditLog.objects.count(), 2)

    # --- country blocks, inheritance -------------------------------------

    def test_country_blocks_preserve_inactive_and_unknown_codes(self):
        row = ParcelCategory.objects.get(key="clothing")
        row.blocked_destination_countries = ["FR", "IN", "ZZ"]
        row.save()
        staff_login(self.client, self.owner)
        response = self.client.get(edit_url(row))
        self.assertEqual(response.status_code, 200)
        form = response.context["form"]
        choices = dict(form.fields["blocked_destination_countries"].choices)
        self.assertIn("India (inactive)", choices["IN"])
        self.assertIn("not in the country catalogue", choices["ZZ"])
        nonce = response.context["form_nonce"]
        expected = response.context["expected_state"]
        posted = self.edit_payload(
            row,
            nonce,
            expected,
            blocked_destination_countries=["FR", "IN", "ZZ"],
            label_en="Apparel & wear",
        )
        self.assertEqual(self.client.post(edit_url(row), posted).status_code, 302)
        row.refresh_from_db()
        self.assertEqual(row.blocked_destination_countries, ["FR", "IN", "ZZ"])
        self.assertEqual(row.label_en, "Apparel & wear")

    def test_country_block_options_render_individual_tick_boxes(self):
        row = ParcelCategory.objects.get(key="clothing")
        staff_login(self.client, self.owner)
        page = self.client.get(edit_url(row))
        self.assertEqual(page.status_code, 200)
        widget = page.context["form"].fields["blocked_destination_countries"].widget
        self.assertEqual(widget.attrs, {})
        ticks = page.content.decode().split('<div class="adm-ticks"')[1].split("</div>")[0]
        inputs = re.findall(
            r'<input[^>]*name="blocked_destination_countries"[^>]*>', ticks
        )
        self.assertEqual(len(inputs), 3)
        self.assertEqual(ticks.count('<label class="check">'), 3)
        for tag in inputs:
            self.assertIn('type="checkbox"', tag)
            self.assertNotIn("required", tag)

    def test_child_shows_inherited_restrictions_and_cannot_bypass_parent(self):
        root = ParcelCategory.objects.get(key="clothing")
        child = ParcelCategory.objects.get(key="clothes")
        root.blocked_destination_countries = ["DZ"]
        root.requires_approval = True
        root.save()
        staff_login(self.client, self.viewer)
        page = self.client.get(CATALOGUE)
        body = page.content.decode()
        line = row_html(body, child)
        self.assertIn("The group blocks Algeria.", line)
        self.assertIn("As its group", line)
        self.assertIn("Staff approve", line)
        self.assertTrue(effective_approval(root, child))
        # The authority posting reads agrees: DZ has no clothing branch.
        self.assertNotIn("clothing", {r.key for r, _ in category_tree(country_code="DZ")})
        self.assertIn("clothing", {r.key for r, _ in category_tree(country_code="FR")})

        staff_login(self.client, self.owner)
        edit_page = self.client.get(edit_url(child)).content.decode()
        group_card = section_html(edit_page, "st-cat-group")
        self.assertIn("<dt>Blocked in</dt><dd>Algeria</dd>", group_card)
        self.assertIn("<dt>Approval</dt><dd>Staff approve", group_card)
        in_use = section_html(edit_page, "st-cat-in-use")
        self.assertIn("<dt>Blocked in</dt><dd>Algeria</dd>", in_use)
        self.assertIn("<small>Follows the group</small>", in_use)

        # Switching the parent off hides the active child too.
        nonce, expected = self.open_edit(root)
        self.assertEqual(
            self.client.post(
                edit_url(root),
                self.edit_payload(root, nonce, expected, active=None),
            ).status_code,
            302,
        )
        nonce, expected = self.open_edit(child)
        self.assertEqual(
            self.client.post(
                edit_url(child),
                self.edit_payload(
                    child,
                    nonce,
                    expected,
                    active="on",
                    blocked_destination_countries=["FR"],
                ),
            ).status_code,
            302,
        )
        child.refresh_from_db()
        self.assertTrue(child.active)
        public_keys = {
            row.key
            for root, children in category_tree()
            for row in (root, *children)
        }
        self.assertNotIn("clothing", public_keys)
        self.assertNotIn("clothes", public_keys)
        staff_login(self.client, self.viewer)
        body = self.client.get(CATALOGUE).content.decode()
        line = row_html(body, child)
        self.assertIn("Off</span>", line)
        self.assertNotIn("Offered", line)
        self.assertIn("Switched on, but its group is off.", line)

    # --- historical declarations -----------------------------------------

    def test_editing_category_never_rewrites_historical_declarations(self):
        sender = User.objects.create_user(
            username="catalogue-sender@example.com",
            email="catalogue-sender@example.com",
            password="Pass-12345!",
        )
        pickup = make_locality("Paris", "48.856600", "2.352200", country_code="FR")
        delivery = make_locality("Algiers", "36.753800", "3.058800", country_code="DZ")
        now = timezone.now()
        snapshot = [{"category": "phones", "label": "Phones", "requires_approval": False}]
        request = DeliveryRequest.objects.create(
            sender=sender,
            kind=ParcelRequest.Kind.DELIVERY,
            pickup_place=pickup,
            delivery_place=delivery,
            ready_window_start=now + timedelta(days=1),
            ready_window_end=now + timedelta(days=1, hours=2),
            deadline_at=now + timedelta(days=3),
            actual_weight_kg=Decimal("2.50"),
            declared_value_eur_cents=10_000,
            traveler_reward_eur_cents=2_000,
            title="Historical parcel",
            category="phones",
            item_type="phones",
            products=snapshot,
            description_is_accurate=True,
            item_is_legal=True,
            no_prohibited_goods=True,
            declared_value_is_accurate=True,
            customs_responsibilities_understood=True,
        )
        row = ParcelCategory.objects.get(key="phones")
        staff_login(self.client, self.owner)
        nonce, expected = self.open_edit(row)
        self.assertEqual(
            self.client.post(
                edit_url(row),
                self.edit_payload(row, nonce, expected, label_en="Mobile phones"),
            ).status_code,
            302,
        )
        row.refresh_from_db()
        self.assertEqual((row.key, row.label_en), ("phones", "Mobile phones"))
        request.refresh_from_db()
        self.assertEqual(request.category, "phones")
        self.assertEqual(request.products, snapshot)

    # --- effective rules: envelope, actual weight and direct selectability

    def test_effective_rules_show_documents_envelope_and_books_child(self):
        documents = ParcelCategory.objects.get(key="documents")
        self.assertEqual(effective_weight(documents), ("envelope", None))
        staff_login(self.client, self.owner)
        nonce = self.open_new()
        response = self.client.post(
            NEW,
            self.create_payload(
                nonce,
                key="books",
                label_en="Books",
                label_fr="Livres",
                label_ar="كتب",
                parent=str(documents.pk),
                active="on",
                requires_approval="inherit",
                proof_mode="inherit",
                weight_mode="actual",
            ),
        )
        self.assertEqual(response.status_code, 302)
        books = ParcelCategory.objects.get(key="books")
        self.assertEqual(
            (
                books.parent_id,
                books.requires_approval,
                books.proof_mode,
                books.weight_mode,
            ),
            (documents.pk, None, "inherit", "actual"),
        )
        self.assertEqual(effective_weight(documents, books), ("actual", None))
        self.assertIsNone(effective_prompt(documents, books))
        self.assertFalse(effective_approval(documents, books))
        # Documents stays directly selectable because its weight rule is envelope.
        tree = {
            root.key: [child.key for child in children]
            for root, children in category_tree()
        }
        self.assertEqual(tree["documents"], ["books"])
        staff_login(self.client, self.viewer)
        page = self.client.get(CATALOGUE)
        self.assertEqual(page.status_code, 200)
        groups = {group["root"]["key"]: group for group in page.context["groups"]}
        docs_row = groups["documents"]["root"]
        books_row = groups["documents"]["children"][0]
        self.assertEqual(docs_row["availability"], "Offered")
        self.assertFalse(docs_row["is_group"])
        self.assertEqual(docs_row["effective"]["weight_mode"], "envelope")
        self.assertEqual(
            docs_row["effective"]["weight_label"],
            "Counted as an envelope, usual weight",
        )
        self.assertEqual(books_row["availability"], "Offered")
        self.assertEqual(books_row["effective"]["weight_mode"], "actual")
        self.assertEqual(books_row["effective"]["weight_label"], "Weighed")
        self.assertEqual(books_row["effective"]["weight_note"], "Set here")
        self.assertEqual(books_row["effective"]["approval_label"], "Not needed")
        self.assertEqual(books_row["effective"]["proof_label"], "Not needed")
        body = page.content.decode()
        self.assertIn(
            "Counted as an envelope, usual weight", row_html(body, documents)
        )
        line = row_html(body, books)
        self.assertIn("Weighed, unlike its group", line)
        # No approval and no proof: the rule column says nothing is asked.
        self.assertIn('<span class="hid">Nothing</span>', line)

    # --- explicit approval choice, null vs false --------------------------

    def test_approval_explicit_choices_none_vs_false_and_required_on_post(self):
        root = ParcelCategory.objects.get(key="clothing")
        child = ParcelCategory.objects.get(key="clothes")
        self.assertIsNone(child.requires_approval)
        staff_login(self.client, self.owner)
        page = self.client.get(edit_url(child))
        self.assertEqual(page.status_code, 200)
        self.assertEqual(page.context["form"].initial["requires_approval"], "inherit")
        self.assertIn("Follow the group", page.content.decode())
        root_form = self.client.get(edit_url(root)).context["form"]
        self.assertEqual(root_form.initial["requires_approval"], "off")
        new_page = self.client.get(NEW)
        self.assertEqual(new_page.status_code, 200)
        self.assertNotIn("requires_approval", new_page.context["form"].initial)

        # A child explicitly off stores false, distinct from inherit's null.
        nonce, expected = self.open_edit(child)
        response = self.client.post(
            edit_url(child),
            self.edit_payload(child, nonce, expected, requires_approval="off"),
        )
        self.assertEqual(response.status_code, 302)
        child.refresh_from_db()
        self.assertIs(child.requires_approval, False)
        audit = AdminAuditLog.objects.get(action="parcel_category.updated")
        self.assertIsNone(audit.before["requires_approval"])
        self.assertIs(audit.after["requires_approval"], False)

        # The same explicit off again is a no-op, with no second audit row.
        nonce, expected = self.open_edit(child)
        response = self.client.post(
            edit_url(child),
            self.edit_payload(child, nonce, expected, requires_approval="off"),
        )
        self.assertEqual(response.status_code, 302)
        self.assertEqual(AdminAuditLog.objects.count(), 1)

        # Back to inherit stores null again and is audited as a change.
        nonce, expected = self.open_edit(child)
        response = self.client.post(
            edit_url(child),
            self.edit_payload(child, nonce, expected, requires_approval="inherit"),
        )
        self.assertEqual(response.status_code, 302)
        child.refresh_from_db()
        self.assertIsNone(child.requires_approval)
        audit = AdminAuditLog.objects.first()
        self.assertIs(audit.before["requires_approval"], False)
        self.assertIsNone(audit.after["requires_approval"])
        self.assertEqual(AdminAuditLog.objects.count(), 2)

        # Missing choices never silently downgrade: refused, nothing saved.
        for field in ("requires_approval", "proof_mode", "weight_mode"):
            nonce, expected = self.open_edit(child)
            payload = self.edit_payload(child, nonce, expected, **{field: None})
            response = self.client.post(edit_url(child), payload)
            self.assertEqual(response.status_code, 200, field)
            self.assertIn(field, response.context["form"].errors)
            self.assertEqual(AdminAuditLog.objects.count(), 2)

        # A top-level category cannot follow a parent.
        nonce, expected = self.open_edit(root)
        response = self.client.post(
            edit_url(root),
            self.edit_payload(root, nonce, expected, requires_approval="inherit"),
        )
        self.assertEqual(response.status_code, 200)
        self.assertIn("requires_approval", response.context["form"].errors)
        root.refresh_from_db()
        self.assertIs(root.requires_approval, False)
        self.assertEqual(AdminAuditLog.objects.count(), 2)
        nonce = self.open_new()
        response = self.client.post(
            NEW, self.create_payload(nonce, requires_approval="inherit")
        )
        self.assertEqual(response.status_code, 200)
        self.assertFalse(ParcelCategory.objects.filter(key="fragile_goods").exists())
        self.assertIn(
            "category on its own has no group to follow", response.content.decode()
        )

    def test_root_edit_approval_switch_hidden_off_fallback_and_refusals(self):
        root = ParcelCategory.objects.get(key="clothing")
        child = ParcelCategory.objects.get(key="clothes")
        staff_login(self.client, self.owner)
        page = self.client.get(edit_url(root))
        self.assertEqual(page.status_code, 200)
        form = page.context["form"]
        self.assertTrue(form.is_root)
        self.assertEqual(form.initial["requires_approval"], "off")
        self.assertEqual(
            dict(form.fields["proof_mode"].choices)["inherit"],
            "Usual rule, no proof",
        )
        self.assertEqual(
            dict(form.fields["weight_mode"].choices)["inherit"],
            "Usual rule, weighed",
        )
        html = str(form["requires_approval"])
        self.assertIn(
            '<input type="hidden" name="requires_approval" value="off">', html
        )
        self.assertIn('type="checkbox"', html)
        self.assertIn('role="switch"', html)
        self.assertIn('value="on"', html)
        self.assertNotIn("checked", html)
        self.assertNotIn("required", html)
        body = page.content.decode()
        tags = re.findall(r'<input[^>]*name="requires_approval"[^>]*>', body)
        self.assertTrue(
            any('type="hidden"' in tag and 'value="off"' in tag for tag in tags)
        )
        checkboxes = [tag for tag in tags if 'type="checkbox"' in tag]
        self.assertEqual(len(checkboxes), 1)
        for attr in ('role="switch"', 'value="on"'):
            self.assertIn(attr, checkboxes[0])

        ParcelCategory.objects.filter(pk=root.pk).update(requires_approval=True)
        root.refresh_from_db()
        checked = str(
            self.client.get(edit_url(root)).context["form"]["requires_approval"]
        )
        self.assertIn("checked", checked)

        # A child keeps the explicit three-state radios.
        child_form = self.client.get(edit_url(child)).context["form"]
        self.assertFalse(child_form.is_root)
        child_html = str(child_form["requires_approval"])
        self.assertIn('type="radio"', child_html)
        self.assertNotIn('type="checkbox"', child_html)
        self.assertIn("Follow the group", child_html)

        # Missing or invalid values are refused, never read as off.
        root.requires_approval = False
        root.save()
        for value in (None, "inherit", "maybe"):
            nonce, expected = self.open_edit(root)
            response = self.client.post(
                edit_url(root),
                self.edit_payload(root, nonce, expected, requires_approval=value),
            )
            self.assertEqual(response.status_code, 200, value)
            self.assertIn("requires_approval", response.context["form"].errors)
            self.assertEqual(AdminAuditLog.objects.count(), 0)
        root.refresh_from_db()
        self.assertIs(root.requires_approval, False)

        # A checked switch submits off then on; the last value turns it on.
        nonce, expected = self.open_edit(root)
        response = self.client.post(
            edit_url(root),
            self.edit_payload(
                root, nonce, expected, requires_approval=["off", "on"]
            ),
        )
        self.assertEqual(response.status_code, 302)
        root.refresh_from_db()
        self.assertIs(root.requires_approval, True)

    # --- proof rules ------------------------------------------------------

    def test_proof_mode_prompts_rtl_and_forced_approval(self):
        medicine = ParcelCategory.objects.get(key="medicine")
        staff_login(self.client, self.owner)
        nonce, expected = self.open_edit(medicine)
        response = self.client.post(
            edit_url(medicine),
            self.edit_payload(
                medicine,
                nonce,
                expected,
                requires_approval="off",
                proof_mode="required",
                proof_prompt_en="  Show the box and expiry date  ",
                proof_prompt_fr="Montrez la boîte et la date",
                proof_prompt_ar="أظهر العلبة وتاريخ الانتهاء",
            ),
        )
        self.assertEqual(response.status_code, 302)
        medicine.refresh_from_db()
        self.assertEqual(medicine.proof_mode, "required")
        self.assertEqual(medicine.proof_prompt_en, "Show the box and expiry date")
        self.assertEqual(medicine.proof_prompt_fr, "Montrez la boîte et la date")
        self.assertEqual(medicine.proof_prompt_ar, "أظهر العلبة وتاريخ الانتهاء")
        self.assertIs(medicine.requires_approval, False)
        prompt = {
            "en": "Show the box and expiry date",
            "fr": "Montrez la boîte et la date",
            "ar": "أظهر العلبة وتاريخ الانتهاء",
        }
        self.assertEqual(effective_prompt(medicine), prompt)
        self.assertTrue(effective_approval(medicine))
        audit = AdminAuditLog.objects.get(action="parcel_category.updated")
        self.assertEqual(audit.after["proof_mode"], "required")
        self.assertEqual(audit.after["proof_prompt_ar"], "أظهر العلبة وتاريخ الانتهاء")
        self.assertIs(audit.after["requires_approval"], False)

        staff_login(self.client, self.viewer)
        page = self.client.get(CATALOGUE)
        self.assertEqual(page.status_code, 200)
        body = page.content.decode()
        line = row_html(body, medicine)
        self.assertIn("Staff approve", line)
        self.assertIn("Proof needed", line)
        self.assertIn("A needed proof always means approval too.", body)
        self.assertIn("أظهر العلبة وتاريخ الانتهاء", body)
        self.assertIn('dir="rtl"', body)

        staff_login(self.client, self.owner)
        edit_page = self.client.get(edit_url(medicine))
        edit_body = edit_page.content.decode()
        self.assertEqual(edit_page.status_code, 200)
        self.assertIn("Rules in use", edit_body)
        self.assertIn(
            "A needed proof always means approval.",
            section_html(edit_body, "st-cat-in-use"),
        )
        self.assertIn("Montrez la boîte et la date", edit_body)
        self.assertIn('lang="ar"', edit_body)
        self.assertIn("أظهر العلبة وتاريخ الانتهاء", edit_body)

    def test_proof_validation_and_child_overrides(self):
        medicine = ParcelCategory.objects.get(key="medicine")
        staff_login(self.client, self.owner)
        invalid_cases = (
            {
                "proof_mode": "required",
                "proof_prompt_en": "",
                "proof_prompt_fr": "f",
                "proof_prompt_ar": "ع",
            },
            {
                "proof_mode": "required",
                "proof_prompt_en": "   ",
                "proof_prompt_fr": "f",
                "proof_prompt_ar": "ع",
            },
            {
                "proof_mode": "required",
                "proof_prompt_en": "e",
                "proof_prompt_fr": "",
                "proof_prompt_ar": "ع",
            },
            {
                "proof_mode": "required",
                "proof_prompt_en": "e",
                "proof_prompt_fr": "f",
                "proof_prompt_ar": "   ",
            },
            {
                "proof_mode": "required",
                "proof_prompt_en": "a" * 241,
                "proof_prompt_fr": "f",
                "proof_prompt_ar": "ع",
            },
            {
                "proof_mode": "inherit",
                "proof_prompt_en": "Prompt",
                "proof_prompt_fr": "",
                "proof_prompt_ar": "",
            },
            {
                "proof_mode": "off",
                "proof_prompt_en": "",
                "proof_prompt_fr": "Prompt",
                "proof_prompt_ar": "",
            },
        )
        for overrides in invalid_cases:
            with self.subTest(overrides=overrides):
                nonce, expected = self.open_edit(medicine)
                response = self.client.post(
                    edit_url(medicine),
                    self.edit_payload(medicine, nonce, expected, **overrides),
                )
                self.assertEqual(response.status_code, 200)
                self.assertEqual(AdminAuditLog.objects.count(), 0)
        medicine.refresh_from_db()
        self.assertEqual(medicine.proof_mode, "inherit")
        self.assertEqual(medicine.proof_prompt_en, "")

        # A root requires proof; a child inherits it and cannot approve less.
        nonce, expected = self.open_edit(medicine)
        self.assertEqual(
            self.client.post(
                edit_url(medicine),
                self.edit_payload(
                    medicine,
                    nonce,
                    expected,
                    requires_approval="off",
                    proof_mode="required",
                    proof_prompt_en="Show the box",
                    proof_prompt_fr="Montrez la boîte",
                    proof_prompt_ar="أظهر العلبة",
                ),
            ).status_code,
            302,
        )
        medicine.refresh_from_db()
        nonce = self.open_new()
        self.assertEqual(
            self.client.post(
                NEW,
                self.create_payload(
                    nonce,
                    key="prescription",
                    label_en="Prescription",
                    label_fr="Ordonnance",
                    label_ar="وصفة طبية",
                    parent=str(medicine.pk),
                    active="on",
                    requires_approval="off",
                    proof_mode="inherit",
                    weight_mode="inherit",
                ),
            ).status_code,
            302,
        )
        child = ParcelCategory.objects.get(key="prescription")
        self.assertIs(child.requires_approval, False)
        self.assertEqual(
            effective_prompt(medicine, child),
            {"en": "Show the box", "fr": "Montrez la boîte", "ar": "أظهر العلبة"},
        )
        self.assertTrue(effective_approval(medicine, child))
        line = row_html(self.client.get(CATALOGUE).content.decode(), child)
        self.assertIn("Staff approve", line)
        self.assertIn("Proof needed", line)

        # Turning the child's proof off cancels it and its forced approval.
        nonce, expected = self.open_edit(child)
        self.assertEqual(
            self.client.post(
                edit_url(child),
                self.edit_payload(child, nonce, expected, proof_mode="off"),
            ).status_code,
            302,
        )
        child.refresh_from_db()
        self.assertEqual(child.proof_mode, "off")
        self.assertIsNone(effective_prompt(medicine, child))
        self.assertFalse(effective_approval(medicine, child))

        # Switching the root's proof off alone is refused while prompts remain.
        medicine.refresh_from_db()
        nonce, expected = self.open_edit(medicine)
        response = self.client.post(
            edit_url(medicine),
            self.edit_payload(medicine, nonce, expected, proof_mode="off"),
        )
        self.assertEqual(response.status_code, 200)
        self.assertIn("proof_prompt_en", response.context["form"].errors)
        medicine.refresh_from_db()
        self.assertEqual(medicine.proof_mode, "required")

        # Clearing the prompts as well switches the root's proof off.
        nonce, expected = self.open_edit(medicine)
        self.assertEqual(
            self.client.post(
                edit_url(medicine),
                self.edit_payload(
                    medicine,
                    nonce,
                    expected,
                    proof_mode="off",
                    proof_prompt_en="",
                    proof_prompt_fr="",
                    proof_prompt_ar="",
                ),
            ).status_code,
            302,
        )
        medicine.refresh_from_db()
        self.assertEqual(
            (
                medicine.proof_mode,
                medicine.proof_prompt_en,
                medicine.proof_prompt_fr,
                medicine.proof_prompt_ar,
            ),
            ("off", "", "", ""),
        )

    # --- weight rules -----------------------------------------------------

    def test_weight_validation_decimal_state_and_stale(self):
        documents = ParcelCategory.objects.get(key="documents")
        self.assertEqual(documents.weight_mode, "envelope")
        self.assertIsNone(documents.default_weight_kg)
        staff_login(self.client, self.owner)
        page = self.client.get(edit_url(documents))
        form = page.context["form"]
        self.assertEqual(form.initial["weight_mode"], "envelope")
        self.assertIsNone(form.initial["default_weight_kg"])
        self.assertIn(
            "Counted as an envelope, usual weight",
            section_html(page.content.decode(), "st-cat-in-use"),
        )

        nonce, expected = self.open_edit(documents)
        response = self.client.post(
            edit_url(documents),
            self.edit_payload(documents, nonce, expected, default_weight_kg="0.50"),
        )
        self.assertEqual(response.status_code, 302)
        documents.refresh_from_db()
        self.assertEqual(documents.default_weight_kg, Decimal("0.50"))
        self.assertEqual(effective_weight(documents), ("envelope", Decimal("0.50")))
        audit = AdminAuditLog.objects.get(action="parcel_category.updated")
        self.assertIsNone(audit.before["default_weight_kg"])
        self.assertEqual(audit.after["default_weight_kg"], "0.50")

        page = self.client.get(edit_url(documents))
        self.assertEqual(
            page.context["form"].initial["default_weight_kg"], Decimal("0.50")
        )
        body = page.content.decode()
        self.assertIn('value="0.50"', body)
        self.assertIn(
            "Counted as an envelope, 0.50 kg", section_html(body, "st-cat-in-use")
        )
        self.assertIn("Rules in use", body)

        # Identical Decimal again is a no-op.
        nonce, expected = self.open_edit(documents)
        response = self.client.post(
            edit_url(documents), self.edit_payload(documents, nonce, expected)
        )
        self.assertEqual(response.status_code, 302)
        self.assertEqual(AdminAuditLog.objects.count(), 1)

        # A change elsewhere after opening the form makes the old token stale.
        nonce, expected = self.open_edit(documents)
        ParcelCategory.objects.filter(pk=documents.pk).update(
            default_weight_kg=Decimal("1.00")
        )
        response = self.client.post(
            edit_url(documents),
            self.edit_payload(documents, nonce, expected, label_en="Stale weight"),
        )
        self.assertEqual(response.status_code, 302)
        documents.refresh_from_db()
        self.assertEqual(
            (documents.default_weight_kg, documents.label_en),
            (Decimal("1.00"), "Documents"),
        )
        self.assertEqual(AdminAuditLog.objects.count(), 1)

        # Bounds accepted; zero, negatives, over 100 and extra precision refused.
        for value in ("0", "0.00", "100.01", "-1", "1.234", "abc"):
            nonce, expected = self.open_edit(documents)
            response = self.client.post(
                edit_url(documents),
                self.edit_payload(documents, nonce, expected, default_weight_kg=value),
            )
            self.assertEqual(response.status_code, 200, value)
            self.assertEqual(AdminAuditLog.objects.count(), 1)
        for value in ("0.01", "100.00"):
            nonce, expected = self.open_edit(documents)
            response = self.client.post(
                edit_url(documents),
                self.edit_payload(documents, nonce, expected, default_weight_kg=value),
            )
            self.assertEqual(response.status_code, 302, value)
        documents.refresh_from_db()
        self.assertEqual(documents.default_weight_kg, Decimal("100.00"))

        # Empty clears the default back to the marketplace step.
        nonce, expected = self.open_edit(documents)
        response = self.client.post(
            edit_url(documents),
            self.edit_payload(documents, nonce, expected, default_weight_kg=""),
        )
        self.assertEqual(response.status_code, 302)
        documents.refresh_from_db()
        self.assertIsNone(documents.default_weight_kg)

        # A default weight is refused with inherit or actual.
        for mode in ("inherit", "actual"):
            nonce, expected = self.open_edit(documents)
            response = self.client.post(
                edit_url(documents),
                self.edit_payload(
                    documents,
                    nonce,
                    expected,
                    weight_mode=mode,
                    default_weight_kg="0.50",
                ),
            )
            self.assertEqual(response.status_code, 200, mode)
            self.assertIn("default_weight_kg", response.context["form"].errors)

        # Switching to actual is allowed when the default is emptied.
        nonce, expected = self.open_edit(documents)
        response = self.client.post(
            edit_url(documents),
            self.edit_payload(
                documents, nonce, expected, weight_mode="actual", default_weight_kg=""
            ),
        )
        self.assertEqual(response.status_code, 302)
        documents.refresh_from_db()
        self.assertEqual(
            (documents.weight_mode, documents.default_weight_kg), ("actual", None)
        )
        self.assertEqual(effective_weight(documents), ("actual", None))

    # --- state fingerprint ------------------------------------------------

    def test_state_token_distinguishes_null_and_false_and_stale(self):
        child = ParcelCategory.objects.get(key="clothes")
        self.assertIsNone(child.requires_approval)
        null_state = category_state(child)
        self.assertIsNone(null_state["requires_approval"])
        self.assertIsNone(null_state["default_weight_kg"])
        staff_login(self.client, self.owner)
        nonce, expected = self.open_edit(child)
        ParcelCategory.objects.filter(pk=child.pk).update(requires_approval=False)
        child.refresh_from_db()
        false_state = category_state(child)
        self.assertIs(false_state["requires_approval"], False)
        self.assertNotEqual(state_token(null_state), state_token(false_state))
        response = self.client.post(
            edit_url(child),
            self.edit_payload(child, nonce, expected, label_en="Stale approval"),
        )
        self.assertEqual(response.status_code, 302)
        child.refresh_from_db()
        self.assertEqual((child.label_en, child.requires_approval), ("Clothes", False))
        self.assertEqual(AdminAuditLog.objects.count(), 0)

        documents = ParcelCategory.objects.get(key="documents")
        documents.default_weight_kg = Decimal("0.5")
        self.assertEqual(category_state(documents)["default_weight_kg"], "0.50")

    # --- CSRF and form structure -----------------------------------------

    def test_csrf_is_enforced_on_catalogue_writes(self):
        client = Client(enforce_csrf_checks=True)
        staff_login(client, self.owner)
        page = client.get(NEW)
        self.assertEqual(page.status_code, 200)
        payload = self.create_payload(page.context["form_nonce"])
        refused = client.post(NEW, payload)
        self.assertEqual(refused.status_code, 403)
        self.assertFalse(ParcelCategory.objects.filter(key="fragile_goods").exists())
        self.assertEqual(AdminAuditLog.objects.count(), 0)
        payload["csrfmiddlewaretoken"] = page.context["csrf_token"]
        saved = client.post(NEW, payload)
        self.assertEqual(saved.status_code, 302)
        self.assertTrue(ParcelCategory.objects.filter(key="fragile_goods").exists())
        self.assertEqual(AdminAuditLog.objects.count(), 1)

    def test_form_groups_fields_active_switch_role_and_initial_values(self):
        documents = ParcelCategory.objects.get(key="documents")
        staff_login(self.client, self.owner)
        response = self.client.get(edit_url(documents))
        self.assertEqual(response.status_code, 200)
        body = response.content.decode()
        for heading in (
            "Names",
            "Who can choose it",
            "Approval before it goes live",
            "Proof from the sender",
            "Weight",
        ):
            self.assertIn(f">{heading}</h2>", body)
        self.assertIn('role="switch"', body)
        self.assertIn('for="id_active"', body)
        self.assertIn(">Offered to senders</b>", body)
        self.assertIn('name="proof_prompt_ar"', body)
        self.assertIn('dir="rtl"', body)
        self.assertIn('maxlength="240"', body)
        form = response.context["form"]
        self.assertEqual(form.initial["requires_approval"], "off")
        self.assertEqual(form.initial["proof_mode"], "inherit")
        self.assertEqual(form.initial["weight_mode"], "envelope")
        self.assertEqual(form.initial["proof_prompt_en"], "")
        self.assertIsNone(form.initial["default_weight_kg"])
        self.assertEqual(form.fields["active"].widget.attrs["role"], "switch")
        self.assertEqual(form.fields["proof_prompt_ar"].widget.attrs["dir"], "rtl")
        self.assertEqual(form.fields["proof_prompt_ar"].widget.attrs["lang"], "ar")
        descriptions = [response.context["description"]]
        new_page = self.client.get(NEW)
        descriptions.append(new_page.context["description"])
        for text in descriptions:
            self.assertNotIn(";", text)
            self.assertNotIn(":", text)
        for checked_form in (form, new_page.context["form"]):
            for field in checked_form:
                self.assertNotIn(";", field.help_text)
                self.assertNotIn(":", field.help_text)


class CatalogueHelperRegistriesTests(SimpleTestCase):
    """The catalogue routes stay console-only and guided in the admin helper."""

    def test_catalogue_writes_are_never_helper_actions_and_have_guidance(self):
        for route in ("catalogue-new", "catalogue-edit"):
            self.assertIn(route, actions.NEVER)
            self.assertNotIn(route, actions.CONSOLE_POSTS)
            self.assertIn("two-step", actions.NEVER[route])
            self.assertIn("audit", actions.NEVER[route])
        task = next(task for task in tasks.TASKS if task.route == "admin_console:catalogue")
        self.assertEqual(task.permission, ("view_settings",))
        self.assertEqual(set(task.covers), {"catalogue", "catalogue-new", "catalogue-edit"})
        steps = " ".join(task.steps)
        for word in ("view_settings", "manage_settings", "two-step", "reason"):
            self.assertIn(word, steps)
        self.assertEqual(actions.for_task(task.code), ())
        self.assertEqual([code for code in actions.registry() if "catalogue" in code], [])
