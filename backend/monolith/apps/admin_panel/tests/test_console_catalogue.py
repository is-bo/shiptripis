"""Staff console parcel category catalogue editor tests.

The catalogue rules themselves are tested in `apps.parcels.tests`; these tests
prove the editor enforces its own boundaries: AND permissions refreshed on the
locked staff row, fresh two-step codes, CSRF/POST, stale edits, replay,
immutable key and parent, one level, country blocks, inheritance and audit.
"""

from __future__ import annotations

from datetime import timedelta
from decimal import Decimal
from uuid import uuid4

from django.contrib.auth.models import Group, Permission
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone

from apps.accounts.models import User
from apps.admin_helper.tests.world import make_staff
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.two_step import FRESH_MINUTES
from apps.finance.tests.factories import make_locality
from apps.locations.models import Country
from apps.parcels.catalogue import category_tree
from apps.parcels.models import DeliveryRequest, ParcelCategory, ParcelRequest

from .two_step_helpers import staff_login, verify_session

CATALOGUE = reverse("admin_console:catalogue")
NEW = reverse("admin_console:catalogue-new")


def edit_url(row: ParcelCategory) -> str:
    return reverse("admin_console:catalogue-edit", args=(row.pk,))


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
            "reason": "Approved catalogue change",
        }
        if row.active:
            data["active"] = "on"
        if row.requires_approval:
            data["requires_approval"] = "on"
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
            "reason": "Owner asked for a new category",
        }
        data.update(overrides)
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

    def test_write_needs_a_fresh_two_step_code(self):
        self.client.force_login(self.owner)
        stale_at = timezone.now() - timedelta(minutes=FRESH_MINUTES + 1)
        verify_session(self.client, self.owner, at=stale_at)
        nonce = self.open_new()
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

    # --- list and availability -------------------------------------------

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
        self.assertIn("France (FR)", body)
        # Parent before its children, children before the next root.
        positions = [body.index(key) for key in ("documents", "clothing", "clothes", "shoes", "electronics")]
        self.assertEqual(positions, sorted(positions))
        self.assertIn("st-cat-child", body)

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

        # New categories start active on the form; both flags may be off.
        nonce = self.open_new()
        response = self.client.post(
            NEW, self.create_payload(nonce, key="plain_item", active=None)
        )
        self.assertEqual(response.status_code, 302)
        plain = ParcelCategory.objects.get(key="plain_item")
        self.assertEqual((plain.active, plain.requires_approval), (False, False))
        page = self.client.get(CATALOGUE).content.decode()
        self.assertIn("fragile_goods", page)
        self.assertIn("Requires approval", page)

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
        self.assertIn("India (IN) — inactive", choices["IN"])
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

    def test_child_shows_inherited_restrictions_and_cannot_bypass_parent(self):
        root = ParcelCategory.objects.get(key="clothing")
        child = ParcelCategory.objects.get(key="clothes")
        root.blocked_destination_countries = ["DZ"]
        root.requires_approval = True
        root.save()
        staff_login(self.client, self.viewer)
        body = self.client.get(CATALOGUE).content.decode()
        self.assertIn("Parent blocks destinations: DZ.", body)
        self.assertIn("requires approval, so this child does too", body)
        self.assertIn("Inherited from parent:", body)
        # The authority posting reads agrees: DZ has no clothing branch.
        self.assertNotIn("clothing", {r.key for r, _ in category_tree(country_code="DZ")})
        self.assertIn("clothing", {r.key for r, _ in category_tree(country_code="FR")})

        staff_login(self.client, self.owner)
        edit_page = self.client.get(edit_url(child)).content.decode()
        self.assertIn("Parent blocks DZ", edit_page)
        self.assertIn("Parent requires approval", edit_page)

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
        self.assertIn("Not offered — parent is off", body)
        self.assertIn("is off, so this child cannot be offered", body)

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
