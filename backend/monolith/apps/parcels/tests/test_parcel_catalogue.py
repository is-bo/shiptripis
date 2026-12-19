"""The parcel category catalogue: seed, model rules, public read and helpers."""

from __future__ import annotations

from datetime import timedelta
from decimal import Decimal
from unittest.mock import patch

from django.core.cache import cache
from django.core.exceptions import ValidationError
from django.db import connection, transaction
from django.test import TestCase
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone
from rest_framework.permissions import AllowAny
from rest_framework.test import APIClient
from rest_framework.throttling import ScopedRateThrottle

from apps.accounts.models import User
from apps.core.throttles import PUBLIC_READ_THROTTLES, MemberScopedRateThrottle
from apps.finance.tests.factories import make_locality
from apps.locations.models import Place
from apps.parcels.catalogue import (
    WARNING_CODES,
    ParcelCategoryListView,
    category_labels,
    category_tree,
    effective_approval,
    effective_prompt,
    effective_weight,
)
from apps.parcels.models import DeliveryRequest, ParcelCategory, ParcelRequest

CATEGORIES_URL = reverse("parcels-categories")
ROOT_ORDER = [
    "documents",
    "clothing",
    "electronics",
    "beauty_care",
    "food",
    "medicine",
    "other",
]
CHILDREN = {
    "documents": [],
    "medicine": [],
    "other": [],
    "clothing": ["clothes", "shoes", "accessories"],
    "electronics": ["phones", "computers", "other_electronics"],
    "beauty_care": ["perfumes", "cosmetics", "personal_care"],
    "food": ["sweets", "dry_food", "other_packaged_food"],
}
#: key -> (label_en, label_fr, label_ar, distinct Material icon token)
SEED = {
    "documents": ("Documents", "Documents", "مستندات", "description"),
    "clothing": ("Clothing", "Habillement", "الملابس", "checkroom"),
    "clothes": ("Clothes", "Vêtements", "ملابس", "apparel"),
    "shoes": ("Shoes", "Chaussures", "أحذية", "hiking"),
    "accessories": ("Accessories", "Accessoires", "إكسسوارات", "watch"),
    "electronics": ("Electronics", "Électronique", "إلكترونيات", "devices"),
    "phones": ("Phones", "Téléphones", "هواتف", "smartphone"),
    "computers": ("Computers", "Ordinateurs", "حواسيب", "laptop"),
    "other_electronics": (
        "Other electronics",
        "Autres appareils électroniques",
        "إلكترونيات أخرى",
        "headphones",
    ),
    "beauty_care": ("Beauty & care", "Beauté et soins", "الجمال والعناية", "spa"),
    "perfumes": ("Perfumes", "Parfums", "عطور", "local_florist"),
    "cosmetics": ("Cosmetics", "Cosmétiques", "مستحضرات تجميل", "brush"),
    "personal_care": ("Personal care", "Soins personnels", "العناية الشخصية", "soap"),
    "food": ("Food", "Alimentation", "أغذية", "restaurant"),
    "sweets": ("Sweets", "Confiseries", "حلويات", "cake"),
    "dry_food": ("Dry food", "Produits secs", "أطعمة جافة", "rice_bowl"),
    "other_packaged_food": (
        "Other packaged food",
        "Autres produits alimentaires emballés",
        "أطعمة مغلفة أخرى",
        "local_mall",
    ),
    "medicine": ("Medicine", "Médicaments", "أدوية", "medication"),
    "other": ("Other", "Autre", "أخرى", "category"),
}
PUBLIC_NODE_KEYS = {
    "key",
    "labels",
    "icon",
    "sort_order",
    "warning_code",
    "requires_approval",
    "selectable",
    "weight_mode",
    "default_weight_kg",
    "proof_prompt",
    "children",
}


def _custom_category(key: str, *, sort_order: int = 0, **overrides) -> ParcelCategory:
    values = {
        "key": key,
        "label_en": f"Label {key}",
        "label_fr": f"Libellé {key}",
        "label_ar": f"تسمية {key}",
        "sort_order": sort_order,
    }
    values.update(overrides)
    return ParcelCategory.objects.create(**values)


def _nodes(payload: dict) -> dict[str, dict]:
    return {
        row["key"]: row
        for root in payload["categories"]
        for row in [root, *root["children"]]
    }


class ParcelCategorySeedTests(TestCase):
    def test_seed_rows_are_active_selectable_and_distinctly_iconed(self):
        rows = list(ParcelCategory.objects.order_by("sort_order", "key"))
        by_key = {row.key: row for row in rows}
        self.assertEqual(
            (len(rows), [r.key for r in rows if r.parent_id is None]),
            (len(SEED), ROOT_ORDER),
        )
        for root_key in ROOT_ORDER:
            self.assertIsNone(by_key[root_key].parent_id)
            self.assertEqual(
                [r.key for r in rows if r.parent_id == by_key[root_key].pk],
                CHILDREN[root_key],
            )
        for row in rows:
            label_en, label_fr, label_ar, icon = SEED[row.key]
            self.assertEqual(
                (row.label_en, row.label_fr, row.label_ar, row.icon),
                (label_en, label_fr, label_ar, icon),
            )
            self.assertTrue(any("؀" <= char <= "ۿ" for char in row.label_ar))
            self.assertEqual(
                (row.active, row.blocked_destination_countries), (True, [])
            )
            self.assertEqual(
                (row.weight_mode, row.proof_mode),
                ("envelope" if row.key == "documents" else "inherit", "inherit"),
            )
            if row.key != "documents":
                self.assertIsNone(row.default_weight_kg)
            self.assertEqual(
                (row.proof_prompt_en, row.proof_prompt_fr, row.proof_prompt_ar),
                ("", "", ""),
            )
            if row.parent_id is None:
                self.assertIs(row.requires_approval, False)
                self.assertIs(effective_approval(row), False)
                expected_mode = "envelope" if row.key == "documents" else "actual"
                self.assertEqual(effective_weight(row)[0], expected_mode)
                self.assertIsNone(effective_prompt(row))
            else:
                root = next(r for r in rows if r.pk == row.parent_id)
                self.assertIsNone(row.requires_approval)
                self.assertIs(effective_approval(root, row), False)
                self.assertEqual(
                    effective_weight(root, row)[0], effective_weight(root)[0]
                )
                self.assertIsNone(effective_prompt(root, row))
        self.assertEqual(len({row.icon for row in rows}), len(rows))
        self.assertFalse(
            ParcelCategory.objects.filter(key="small_box").exists()
            or ParcelCategory.objects.filter(label_en__iexact="Box").exists()
        )
        self.assertEqual(ParcelRequest.ItemType.SMALL_BOX, "small_box")


class ParcelCategoryValidationTests(TestCase):
    def _category(self, **overrides) -> ParcelCategory:
        values = {
            "key": "custom_cat",
            "label_en": "Custom",
            "label_fr": "Personnalisé",
            "label_ar": "مخصص",
            "sort_order": 5,
        }
        values.update(overrides)
        return ParcelCategory(**values)

    def _assert_invalid(self, instance: ParcelCategory, field: str) -> None:
        with self.assertRaises(ValidationError) as caught:
            instance.save()
        self.assertIn(field, caught.exception.message_dict)

    def test_key_format_labels_defaults_and_blocked_countries(self):
        for bad_key in (
            "Upper",
            "with space",
            "tire-1",
            "café",
            "dot.key",
            "",
            "a" * 33,
        ):
            with self.subTest(key=bad_key), self.assertRaises(ValidationError):
                self._category(key=bad_key).save()
        for field in ("label_en", "label_fr", "label_ar"):
            for value in ("", "   "):
                with (
                    self.subTest(field=field, value=value),
                    self.assertRaises(ValidationError) as caught,
                ):
                    self._category(**{field: value}).save()
                self.assertIn(field, caught.exception.message_dict)
        saved = _custom_category("custom_2")
        self.assertEqual(
            (
                saved.active,
                saved.requires_approval,
                saved.blocked_destination_countries,
                saved.icon,
                saved.sort_order,
            ),
            (True, False, [], "", 0),
        )
        blocked = _custom_category(
            "blocked_ok", blocked_destination_countries=["DZ", "FR"]
        )
        self.assertEqual(blocked.blocked_destination_countries, ["DZ", "FR"])
        for bad in ("DZ", ["dz"], ["FRA"], ["D"], [123], ["DZ", "DZ"]):
            with self.subTest(value=bad):
                self._assert_invalid(
                    self._category(
                        key="blocked_bad", blocked_destination_countries=bad
                    ),
                    "blocked_destination_countries",
                )

    def test_weight_and_proof_inheritance_rules(self):
        saved = _custom_category("rules_default")
        self.assertEqual(
            (
                saved.weight_mode,
                saved.default_weight_kg,
                saved.proof_mode,
                saved.proof_prompt_en,
                saved.proof_prompt_fr,
                saved.proof_prompt_ar,
            ),
            ("inherit", None, "inherit", "", "", ""),
        )
        envelope = _custom_category(
            "envelope_ok",
            weight_mode="envelope",
            default_weight_kg=Decimal("0.01"),
        )
        envelope.default_weight_kg = Decimal("100.00")
        envelope.save()
        self.assertEqual(envelope.default_weight_kg, Decimal("100.00"))
        for mode in ("inherit", "actual"):
            with self.subTest(mode=mode):
                self._assert_invalid(
                    self._category(
                        key=f"weight_{mode}",
                        weight_mode=mode,
                        default_weight_kg=Decimal("1.00"),
                    ),
                    "default_weight_kg",
                )
        for bad in (Decimal("0.00"), Decimal("100.01"), Decimal("-1.00")):
            with self.subTest(weight=bad):
                self._assert_invalid(
                    self._category(
                        key="weight_bad",
                        weight_mode="envelope",
                        default_weight_kg=bad,
                    ),
                    "default_weight_kg",
                )
        with self.assertRaises(ValidationError) as caught:
            self._category(key="bad_mode", weight_mode="grams").save()
        self.assertIn("weight_mode", caught.exception.message_dict)
        root = _custom_category("proof_root")
        self._assert_invalid(
            self._category(
                key="child_weight",
                parent=root,
                default_weight_kg=Decimal("2.00"),
            ),
            "default_weight_kg",
        )
        child_envelope = _custom_category(
            "child_envelope",
            parent=root,
            weight_mode="envelope",
            default_weight_kg=Decimal("1.50"),
        )
        self.assertEqual(child_envelope.default_weight_kg, Decimal("1.50"))
        for field in ("proof_prompt_en", "proof_prompt_fr", "proof_prompt_ar"):
            for value in ("", "   "):
                with (
                    self.subTest(field=field, value=value),
                    self.assertRaises(ValidationError) as caught,
                ):
                    self._category(
                        key="required_bad",
                        proof_mode="required",
                        **{field: value},
                    ).save()
                self.assertIn(field, caught.exception.message_dict)
        required = _custom_category(
            "required_ok",
            proof_mode="required",
            proof_prompt_en="  Sign here  ",
            proof_prompt_fr="Signez ici",
            proof_prompt_ar="وقّع هنا",
        )
        self.assertEqual(
            (
                required.proof_prompt_en,
                required.proof_prompt_fr,
                required.proof_prompt_ar,
            ),
            ("Sign here", "Signez ici", "وقّع هنا"),
        )
        for mode in ("inherit", "off"):
            for field in ("proof_prompt_en", "proof_prompt_fr", "proof_prompt_ar"):
                with self.subTest(mode=mode, field=field):
                    self._assert_invalid(
                        self._category(
                            key=f"prompt_{mode}",
                            proof_mode=mode,
                            **{field: "Prompt"},
                        ),
                        field,
                    )
        blank = _custom_category("prompt_blank", proof_prompt_en="   ")
        self.assertEqual(blank.proof_prompt_en, "")
        with self.assertRaises(ValidationError) as caught:
            self._category(
                key="prompt_long",
                proof_mode="required",
                proof_prompt_en="a" * 241,
                proof_prompt_fr="f",
                proof_prompt_ar="ع",
            ).save()
        self.assertIn("proof_prompt_en", caught.exception.message_dict)
        with self.assertRaises(ValidationError) as caught:
            self._category(key="bad_proof_mode", proof_mode="sometimes").save()
        self.assertIn("proof_mode", caught.exception.message_dict)

    def test_parent_rules_and_key_parent_stability(self):
        root, other = _custom_category("root_cat"), _custom_category("other_root")
        child = _custom_category("child_cat", parent=root)
        leaf = _custom_category("leaf_cat")
        self._assert_invalid(self._category(key="too_deep", parent=child), "parent")
        root.parent = root
        self._assert_invalid(root, "parent")
        root.refresh_from_db()
        root.parent = other
        self._assert_invalid(root, "parent")
        root.refresh_from_db()
        root.key = "renamed_root"
        self._assert_invalid(root, "key")
        leaf.parent = other
        self._assert_invalid(leaf, "parent")
        child.parent = other
        self._assert_invalid(child, "parent")
        stored = {row.key: row for row in ParcelCategory.objects.all()}
        self.assertEqual(
            (
                stored["root_cat"].key,
                stored["root_cat"].parent_id,
                stored["leaf_cat"].parent_id,
                stored["child_cat"].parent_id,
            ),
            ("root_cat", None, None, root.pk),
        )
        stored["root_cat"].active = False
        stored["root_cat"].save()
        self.assertFalse(ParcelCategory.objects.get(key="root_cat").active)


class DeliveryRequestCatalogueFieldsTests(TestCase):
    def setUp(self):
        self.sender = User.objects.create_user(
            username="catalogue-sender@example.com",
            email="catalogue-sender@example.com",
            password="Pass-12345!",
        )
        self.pickup = make_locality("Paris", "48.856600", "2.352200", country_code="FR")
        self.delivery = make_locality(
            "Algiers", "36.753800", "3.058800", country_code="DZ"
        )
        self.now = timezone.now()

    def _delivery(self, **overrides) -> DeliveryRequest:
        values = {
            "sender": self.sender,
            "kind": ParcelRequest.Kind.DELIVERY,
            "pickup_place": self.pickup,
            "delivery_place": self.delivery,
            "ready_window_start": self.now + timedelta(days=1),
            "ready_window_end": self.now + timedelta(days=1, hours=2),
            "deadline_at": self.now + timedelta(days=3),
            "actual_weight_kg": Decimal("2.50"),
            "declared_value_eur_cents": 10_000,
            "traveler_reward_eur_cents": 2_000,
            "title": "Custom parcel",
            "category": "phones",
            "item_type": "phones",
            "description_is_accurate": True,
            "item_is_legal": True,
            "no_prohibited_goods": True,
            "declared_value_is_accurate": True,
            "customs_responsibilities_understood": True,
        }
        values.update(overrides)
        return DeliveryRequest.objects.create(**values)

    def test_dynamic_keys_and_products_validation(self):
        request = self._delivery()
        self.assertEqual(
            (request.category, request.item_type, request.products),
            ("phones", "phones", []),
        )
        longest = "a" * 32
        fresh = self._delivery(category=longest, item_type=longest)
        self.assertEqual((fresh.category, fresh.item_type), (longest, longest))
        with self.assertRaises(ValidationError):
            self._delivery(category="b" * 33)
        products = [
            {"key": "phones", "labels": {"en": "Phones"}},
            {"key": "medicine", "warning_code": "medicine"},
        ]
        request = self._delivery(products=products)
        request.refresh_from_db()
        self.assertEqual(request.products, products)
        for bad in ({"key": "phones"}, ["phones"], [{"key": "phones"}, "bad"]):
            with (
                self.subTest(products=bad),
                self.assertRaises(ValidationError) as caught,
            ):
                self._delivery(products=bad)
            self.assertIn("products", caught.exception.message_dict)

    def test_products_cannot_change_after_posting(self):
        request = self._delivery(products=[{"key": "phones"}])
        request.products = []
        with self.assertRaises(ValidationError) as caught:
            request.save()
        self.assertIn("products", caught.exception.message_dict)
        loaded = DeliveryRequest.objects.get(pk=request.pk)
        loaded.products.append({"key": "other"})
        with self.assertRaises(ValidationError):
            loaded.save()
        loaded.refresh_from_db()
        loaded.title = "Updated title"
        loaded.save()
        stored = DeliveryRequest.objects.get(pk=request.pk)
        self.assertEqual(
            (stored.title, stored.products), ("Updated title", [{"key": "phones"}])
        )

    def test_get_category_display_reads_stored_labels_without_a_query(self):
        request = self._delivery(
            category="electronics",
            products=[
                {
                    "category": "documents",
                    "category_labels": {
                        "en": "Documents",
                        "fr": "Documents",
                        "ar": "مستندات",
                    },
                },
                {
                    "category": "electronics",
                    "category_labels": {
                        "en": "Electronics",
                        "fr": "Électronique",
                        "ar": "إلكترونيات",
                    },
                },
            ],
        )
        ParcelCategory.objects.filter(key="electronics").update(label_en="Changed live")
        for row in (request, DeliveryRequest.objects.get(pk=request.pk)):
            with CaptureQueriesContext(connection) as captured:
                self.assertEqual(row.get_category_display(), "Electronics")
            self.assertEqual(len(captured.captured_queries), 0)
        self.assertEqual(
            self._delivery(category="medicine").get_category_display(), "medicine"
        )
        self.assertEqual(
            self._delivery(
                category="electronics",
                products=[{"category": "other", "category_labels": {"en": "Other"}}],
            ).get_category_display(),
            "electronics",
        )
        with self.assertRaises(ValidationError) as caught:
            self._delivery(category="", products=[])
        self.assertIn("category", caught.exception.message_dict)
        self.assertEqual(
            DeliveryRequest(category="", products=[]).get_category_display(), ""
        )


class ParcelCategoryEndpointTests(TestCase):
    def setUp(self):
        cache.clear()
        self.addCleanup(cache.clear)

    def _get(self, query: str = "", *, address: str = "198.51.100.30"):
        return APIClient(REMOTE_ADDR=address).get(f"{CATEGORIES_URL}{query}")

    def test_seed_catalogue_is_public_with_exact_shape_and_warning_codes(self):
        response = self._get()
        self.assertEqual(response.status_code, 200)
        payload = response.json()
        self.assertEqual(set(payload), {"categories"})
        self.assertEqual([root["key"] for root in payload["categories"]], ROOT_ORDER)
        nodes = _nodes(payload)
        self.assertEqual(
            (set(nodes), WARNING_CODES),
            (set(SEED), {"medicine": "medicine", "perfumes": "perfumes"}),
        )
        for key, node in nodes.items():
            label_en, label_fr, label_ar, icon = SEED[key]
            self.assertEqual(set(node), PUBLIC_NODE_KEYS)
            self.assertEqual(
                node["labels"], {"en": label_en, "fr": label_fr, "ar": label_ar}
            )
            self.assertEqual(
                (node["icon"], node["warning_code"], node["requires_approval"]),
                (icon, WARNING_CODES.get(key), False),
            )
            self.assertEqual(
                [child["key"] for child in node["children"]], CHILDREN.get(key, [])
            )
        body = response.content.decode()
        self.assertNotIn("small_box", body)
        self.assertNotIn("Box", body)
        _custom_category(
            "books",
            sort_order=15,
            icon="book_icon",
            label_en="Books",
            label_fr="Livres",
            label_ar="كتب",
        )
        _custom_category(
            "tablets",
            sort_order=5,
            parent=ParcelCategory.objects.get(key="electronics"),
        )
        payload = self._get().json()
        self.assertEqual(
            [root["key"] for root in payload["categories"]][:3],
            ["documents", "books", "clothing"],
        )
        nodes = _nodes(payload)
        self.assertEqual(
            nodes["books"]["labels"], {"en": "Books", "fr": "Livres", "ar": "كتب"}
        )
        self.assertEqual(
            (nodes["books"]["icon"], nodes["books"]["warning_code"]),
            ("book_icon", None),
        )
        self.assertEqual(
            [c["key"] for c in nodes["electronics"]["children"]],
            ["tablets", "phones", "computers", "other_electronics"],
        )

    def test_inactive_and_blocked_categories_follow_selectable_rules(self):
        ParcelCategory.objects.filter(key="clothing").update(active=False)
        self.assertFalse(
            {"clothing", *CHILDREN["clothing"]} & set(_nodes(self._get().json()))
        )
        ParcelCategory.objects.filter(key="clothing").update(active=True)
        ParcelCategory.objects.filter(key__in=["clothes", "shoes"]).update(active=False)
        self.assertEqual(
            [c["key"] for c in _nodes(self._get().json())["clothing"]["children"]],
            ["accessories"],
        )
        ParcelCategory.objects.filter(key="accessories").update(active=False)
        self.assertNotIn("clothing", _nodes(self._get().json()))
        dz_place = make_locality("Algiers", "36.753800", "3.058800", country_code="DZ")
        fr_place = make_locality("Paris", "48.856600", "2.352200", country_code="FR")
        ParcelCategory.objects.filter(
            key__in=["electronics", "perfumes", "medicine", *CHILDREN["food"]]
        ).update(blocked_destination_countries=["DZ"])
        dz_nodes = _nodes(self._get(f"?delivery_place_id={dz_place.pk}").json())
        self.assertFalse(
            {
                "electronics",
                "perfumes",
                "food",
                "medicine",
                *CHILDREN["electronics"],
                *CHILDREN["food"],
            }
            & set(dz_nodes)
        )
        self.assertEqual(
            [c["key"] for c in dz_nodes["beauty_care"]["children"]],
            ["cosmetics", "personal_care"],
        )
        fr_nodes = _nodes(self._get(f"?delivery_place_id={fr_place.pk}").json())
        self.assertTrue({"perfumes", "medicine"} <= set(fr_nodes))
        self.assertEqual(
            [c["key"] for c in fr_nodes["electronics"]["children"]],
            CHILDREN["electronics"],
        )
        self.assertEqual(
            [c["key"] for c in fr_nodes["food"]["children"]], CHILDREN["food"]
        )
        plain_nodes = _nodes(self._get().json())
        self.assertTrue({"electronics", "medicine"} <= set(plain_nodes))
        self.assertNotIn("clothing", plain_nodes)

    def test_place_validation_and_payload_privacy(self):
        place = make_locality("Algiers", "36.753800", "3.058800", country_code="DZ")
        Place.objects.filter(pk=place.pk).update(active=False)
        for bad in ("abc", "-1", "0", "999999999", place.pk, "9" * 20):
            with self.subTest(value=bad):
                response = self._get(f"?delivery_place_id={bad}")
                self.assertEqual(
                    (response.status_code, response.json()["code"]),
                    (400, "invalid_delivery_place"),
                )
        self.assertEqual(self._get("?delivery_place_id=").status_code, 200)
        _custom_category(
            "restricted",
            sort_order=1,
            requires_approval=True,
            blocked_destination_countries=["DZ", "TN"],
        )
        response = self._get()
        self.assertEqual(response.status_code, 200)
        body = response.content.decode()
        for forbidden in (
            "blocked_destination_countries",
            "blocked",
            '"DZ"',
            '"TN"',
            '"active"',
            '"parent"',
            '"id"',
            "proof_mode",
            "proof_prompt_en",
            '"inherit"',
            '"off"',
        ):
            self.assertNotIn(forbidden, body)
        nodes = _nodes(response.json())
        self.assertEqual(set(nodes["restricted"]), PUBLIC_NODE_KEYS)
        self.assertIs(nodes["restricted"]["requires_approval"], True)
        self.assertIs(nodes["documents"]["requires_approval"], False)

    def test_public_nodes_expose_tri_state_inheritance_and_overrides(self):
        root = _custom_category(
            "restricted_root", sort_order=20, requires_approval=True
        )
        _custom_category("inherited_on", parent=root)
        _custom_category("overridden_off", parent=root, requires_approval=False)
        plain = _custom_category("plain_root", sort_order=21)
        _custom_category("inherited_off", parent=plain)
        _custom_category("overridden_on", parent=plain, requires_approval=True)
        nodes = _nodes(self._get().json())
        self.assertIs(nodes["restricted_root"]["requires_approval"], True)
        self.assertIs(nodes["inherited_on"]["requires_approval"], True)
        self.assertIs(nodes["overridden_off"]["requires_approval"], False)
        self.assertIs(nodes["plain_root"]["requires_approval"], False)
        self.assertIs(nodes["inherited_off"]["requires_approval"], False)
        self.assertIs(nodes["overridden_on"]["requires_approval"], True)
        stored = {
            row.key: row.requires_approval for row in ParcelCategory.objects.all()
        }
        self.assertIs(stored["restricted_root"], True)
        self.assertIsNone(stored["inherited_on"])
        self.assertIs(stored["overridden_off"], False)
        self.assertIs(stored["plain_root"], False)
        self.assertIsNone(stored["inherited_off"])
        self.assertIs(stored["overridden_on"], True)

    def test_public_nodes_expose_resolved_weight_and_proof_rules(self):
        envelope = _custom_category(
            "envelope_root",
            sort_order=30,
            weight_mode="envelope",
            default_weight_kg=Decimal("0.50"),
            proof_mode="required",
            proof_prompt_en="Show the item",
            proof_prompt_fr="Montrez l'article",
            proof_prompt_ar="اعرض القطعة",
            requires_approval=False,
        )
        _custom_category("envelope_inherited", parent=envelope)
        _custom_category(
            "envelope_actual",
            parent=envelope,
            weight_mode="actual",
            proof_mode="off",
        )
        _custom_category(
            "envelope_child",
            parent=envelope,
            weight_mode="envelope",
            default_weight_kg=Decimal("2.5"),
        )
        plain = _custom_category("plain_weight_root", sort_order=31)
        _custom_category("plain_child_envelope", parent=plain, weight_mode="envelope")
        prompt = {
            "en": "Show the item",
            "fr": "Montrez l'article",
            "ar": "اعرض القطعة",
        }
        with CaptureQueriesContext(connection) as captured:
            response = self._get()
        self.assertEqual(response.status_code, 200)
        self.assertEqual(len(captured.captured_queries), 1)
        nodes = _nodes(response.json())
        documents = nodes["documents"]
        self.assertEqual(documents["weight_mode"], "envelope")
        self.assertIs(documents["selectable"], True)
        self.assertIsNone(documents["proof_prompt"])
        if documents["default_weight_kg"] is not None:
            self.assertEqual(
                documents["default_weight_kg"],
                f"{Decimal(documents['default_weight_kg']):.2f}",
            )
        self.assertEqual(nodes["clothing"]["weight_mode"], "actual")
        self.assertIs(nodes["clothing"]["selectable"], False)
        self.assertIs(nodes["clothes"]["selectable"], True)
        self.assertIsNone(nodes["clothes"]["default_weight_kg"])
        self.assertIsNone(nodes["clothing"]["proof_prompt"])
        self.assertEqual(
            (
                nodes["envelope_root"]["selectable"],
                nodes["envelope_root"]["weight_mode"],
                nodes["envelope_root"]["default_weight_kg"],
                nodes["envelope_root"]["proof_prompt"],
                nodes["envelope_root"]["requires_approval"],
            ),
            (True, "envelope", "0.50", prompt, True),
        )
        inherited = nodes["envelope_inherited"]
        self.assertEqual(
            (
                inherited["selectable"],
                inherited["weight_mode"],
                inherited["default_weight_kg"],
                inherited["proof_prompt"],
                inherited["requires_approval"],
            ),
            (True, "envelope", "0.50", prompt, True),
        )
        self.assertEqual(
            (
                nodes["envelope_actual"]["selectable"],
                nodes["envelope_actual"]["weight_mode"],
                nodes["envelope_actual"]["default_weight_kg"],
                nodes["envelope_actual"]["proof_prompt"],
                nodes["envelope_actual"]["requires_approval"],
            ),
            (True, "actual", None, None, False),
        )
        self.assertEqual(
            (
                nodes["envelope_child"]["weight_mode"],
                nodes["envelope_child"]["default_weight_kg"],
                nodes["envelope_child"]["proof_prompt"],
                nodes["envelope_child"]["requires_approval"],
            ),
            ("envelope", "2.50", prompt, True),
        )
        self.assertEqual(
            (
                nodes["plain_weight_root"]["selectable"],
                nodes["plain_weight_root"]["weight_mode"],
                nodes["plain_weight_root"]["default_weight_kg"],
                nodes["plain_weight_root"]["proof_prompt"],
            ),
            (False, "actual", None, None),
        )
        self.assertEqual(
            (
                nodes["plain_child_envelope"]["selectable"],
                nodes["plain_child_envelope"]["weight_mode"],
                nodes["plain_child_envelope"]["default_weight_kg"],
                nodes["plain_child_envelope"]["proof_prompt"],
            ),
            (True, "envelope", None, None),
        )
        ParcelCategory.objects.filter(
            key__in=["envelope_inherited", "envelope_actual", "envelope_child"]
        ).update(active=False)
        ParcelCategory.objects.filter(key="plain_child_envelope").update(active=False)
        nodes = _nodes(self._get().json())
        self.assertEqual(
            (
                nodes["envelope_root"]["selectable"],
                nodes["envelope_root"]["weight_mode"],
                nodes["envelope_root"]["children"],
            ),
            (True, "envelope", []),
        )
        self.assertNotIn("plain_weight_root", nodes)

    def test_guest_and_member_public_read_throttles(self):
        view = ParcelCategoryListView
        self.assertEqual(
            (view.permission_classes, view.throttle_classes, view.throttle_scope),
            (
                (AllowAny,),
                (*PUBLIC_READ_THROTTLES, MemberScopedRateThrottle),
                "matching_discovery",
            ),
        )
        with patch.dict(
            ScopedRateThrottle.THROTTLE_RATES,
            {"discovery_guest": "2/min", "matching_discovery": "1/min"},
        ):
            guest = APIClient(REMOTE_ADDR="198.51.100.40")
            self.assertEqual(
                [guest.get(CATEGORIES_URL).status_code for _ in range(3)],
                [200, 200, 429],
            )
            self.assertEqual(
                APIClient(REMOTE_ADDR="198.51.100.41").get(CATEGORIES_URL).status_code,
                200,
            )
            member = User.objects.create_user(
                username="member-throttle@example.com",
                email="member-throttle@example.com",
                password="Pass-12345!",
            )
            client = APIClient(REMOTE_ADDR="198.51.100.40")
            client.force_authenticate(user=member)
            self.assertEqual(
                [client.get(CATEGORIES_URL).status_code for _ in range(2)], [200, 429]
            )

    def test_query_count_is_constant_regardless_of_category_count(self):
        place = make_locality("Algiers", "36.753800", "3.058800", country_code="DZ")

        def queries(path: str) -> tuple[int, dict]:
            with CaptureQueriesContext(connection) as captured:
                response = APIClient().get(path)
            self.assertEqual(response.status_code, 200)
            return len(captured.captured_queries), response.json()

        paths = (CATEGORIES_URL, f"{CATEGORIES_URL}?delivery_place_id={place.pk}")
        before = [queries(path)[0] for path in paths]
        for index in range(10):
            _custom_category(
                f"extra_child_{index}",
                parent=_custom_category(f"extra_{index}", sort_order=100 + index),
            )
        after = [queries(path) for path in paths]
        self.assertEqual(
            (before, len(after[0][1]["categories"])),
            ([c for c, _ in after], len(ROOT_ORDER) + 10),
        )
        self.assertLessEqual(after[0][0], 1)
        self.assertLessEqual(after[1][0], 2)
        self.assertEqual(after[0][1], after[1][1])


class ParcelCategoryHelperTests(TestCase):
    def test_category_tree_is_one_ordered_query_and_labels_need_none(self):
        with CaptureQueriesContext(connection) as captured:
            tree = category_tree()
            self.assertEqual(
                [r.key for r, _ in category_tree(country_code="dz")], ROOT_ORDER
            )
            self.assertEqual(
                category_labels(tree[0][0]),
                {"ar": "مستندات", "en": "Documents", "fr": "Documents"},
            )
        self.assertEqual(len(captured.captured_queries), 2)
        self.assertEqual([root.key for root, _ in tree], ROOT_ORDER)
        for root, children in tree:
            self.assertIsInstance(root, ParcelCategory)
            self.assertIsNone(root.parent_id)
            self.assertEqual([child.key for child in children], CHILDREN[root.key])
            self.assertTrue(all(child.parent_id == root.pk for child in children))
        with transaction.atomic(), CaptureQueriesContext(connection) as captured:
            locked = category_tree(lock=True)
        self.assertEqual(len(captured.captured_queries), 1)
        self.assertIn("FOR UPDATE", captured.captured_queries[0]["sql"].upper())
        with CaptureQueriesContext(connection) as captured:
            category_tree()
        self.assertNotIn("FOR UPDATE", captured.captured_queries[0]["sql"].upper())
        self.assertEqual([root.key for root, _ in locked], ROOT_ORDER)

    def test_category_tree_filters_inactive_and_blocked_rows(self):
        _custom_category("restricted", requires_approval=True)
        branch = _custom_category("custom_branch")
        _custom_category("branch_leaf", parent=branch)
        _custom_category("hidden_leaf", parent=branch, active=False)
        _custom_category("city_only")
        ParcelCategory.objects.filter(key__in=["branch_leaf", "city_only"]).update(
            blocked_destination_countries=["DZ"]
        )

        def keys(**kwargs):
            tree = category_tree(**kwargs)
            return {r.key: [c.key for c in ch] for r, ch in tree}, {
                row.key for r, ch in tree for row in (r, *ch)
            }

        grouping, rows = keys()
        self.assertIn("restricted", grouping)
        self.assertTrue(ParcelCategory.objects.get(key="restricted").requires_approval)
        self.assertEqual(grouping["custom_branch"], ["branch_leaf"])
        self.assertIn("city_only", grouping)
        self.assertNotIn("hidden_leaf", rows)
        for country in ("DZ", "dz"):
            grouping, rows = keys(country_code=country)
            self.assertFalse(
                {"custom_branch", "branch_leaf", "city_only"} & (set(grouping) | rows)
            )
        grouping, rows = keys(country_code="FR")
        self.assertEqual(grouping["custom_branch"], ["branch_leaf"])
        self.assertIn("city_only", grouping)

    def test_effective_weight_prompt_and_approval_inheritance(self):
        plain = _custom_category("eff_plain")
        self.assertEqual(effective_weight(plain), ("actual", None))
        self.assertIsNone(effective_prompt(plain))
        self.assertIs(effective_approval(plain), False)
        envelope = _custom_category(
            "eff_envelope",
            weight_mode="envelope",
            default_weight_kg=Decimal("0.50"),
            proof_mode="required",
            proof_prompt_en="Show the item",
            proof_prompt_fr="Montrez l'article",
            proof_prompt_ar="اعرض القطعة",
            requires_approval=False,
        )
        prompt = {
            "en": "Show the item",
            "fr": "Montrez l'article",
            "ar": "اعرض القطعة",
        }
        self.assertEqual(effective_weight(envelope), ("envelope", Decimal("0.50")))
        self.assertEqual(effective_prompt(envelope), prompt)
        self.assertTrue(effective_approval(envelope))
        inherited = _custom_category("eff_inherit", parent=envelope)
        self.assertEqual(
            effective_weight(envelope, inherited), ("envelope", Decimal("0.50"))
        )
        self.assertEqual(effective_prompt(envelope, inherited), prompt)
        self.assertTrue(effective_approval(envelope, inherited))
        actual_child = _custom_category(
            "eff_actual", parent=envelope, weight_mode="actual", proof_mode="off"
        )
        self.assertEqual(
            effective_weight(envelope, actual_child), ("actual", None)
        )
        self.assertIsNone(effective_prompt(envelope, actual_child))
        self.assertIs(effective_approval(envelope, actual_child), False)
        approval_child = _custom_category(
            "eff_approval_off",
            parent=envelope,
            proof_mode="off",
            requires_approval=True,
        )
        self.assertIs(effective_approval(envelope, approval_child), True)
        envelope_child = _custom_category(
            "eff_child_envelope",
            parent=plain,
            weight_mode="envelope",
            default_weight_kg=Decimal("2.5"),
            proof_mode="required",
            proof_prompt_en="Child proof",
            proof_prompt_fr="Preuve enfant",
            proof_prompt_ar="إثبات",
        )
        self.assertEqual(
            effective_weight(plain, envelope_child), ("envelope", Decimal("2.5"))
        )
        self.assertEqual(
            effective_prompt(plain, envelope_child),
            {"en": "Child proof", "fr": "Preuve enfant", "ar": "إثبات"},
        )
        self.assertTrue(effective_approval(plain, envelope_child))
        bare_envelope = _custom_category("eff_bare_envelope", weight_mode="envelope")
        self.assertEqual(effective_weight(bare_envelope), ("envelope", None))
