"""Seed the parcel category catalogue: every category active and selectable,
none needing approval, each with its own Material icon token."""

from django.db import migrations

#: (key, label_en, label_fr, label_ar, icon, sort_order, children). Every row
#: starts active, needs no approval and blocks no destination country.
SEED = (
    ("documents", "Documents", "Documents", "مستندات", "description", 10, ()),
    (
        "clothing",
        "Clothing",
        "Habillement",
        "الملابس",
        "checkroom",
        20,
        (
            ("clothes", "Clothes", "Vêtements", "ملابس", "apparel", 10),
            ("shoes", "Shoes", "Chaussures", "أحذية", "hiking", 20),
            ("accessories", "Accessories", "Accessoires", "إكسسوارات", "watch", 30),
        ),
    ),
    (
        "electronics",
        "Electronics",
        "Électronique",
        "إلكترونيات",
        "devices",
        30,
        (
            ("phones", "Phones", "Téléphones", "هواتف", "smartphone", 10),
            ("computers", "Computers", "Ordinateurs", "حواسيب", "laptop", 20),
            (
                "other_electronics",
                "Other electronics",
                "Autres appareils électroniques",
                "إلكترونيات أخرى",
                "headphones",
                30,
            ),
        ),
    ),
    (
        "beauty_care",
        "Beauty & care",
        "Beauté et soins",
        "الجمال والعناية",
        "spa",
        40,
        (
            ("perfumes", "Perfumes", "Parfums", "عطور", "local_florist", 10),
            ("cosmetics", "Cosmetics", "Cosmétiques", "مستحضرات تجميل", "brush", 20),
            (
                "personal_care",
                "Personal care",
                "Soins personnels",
                "العناية الشخصية",
                "soap",
                30,
            ),
        ),
    ),
    (
        "food",
        "Food",
        "Alimentation",
        "أغذية",
        "restaurant",
        50,
        (
            ("sweets", "Sweets", "Confiseries", "حلويات", "cake", 10),
            ("dry_food", "Dry food", "Produits secs", "أطعمة جافة", "rice_bowl", 20),
            (
                "other_packaged_food",
                "Other packaged food",
                "Autres produits alimentaires emballés",
                "أطعمة مغلفة أخرى",
                "local_mall",
                30,
            ),
        ),
    ),
    ("medicine", "Medicine", "Médicaments", "أدوية", "medication", 60, ()),
    ("other", "Other", "Autre", "أخرى", "category", 70, ()),
)


def _row_defaults(label_en, label_fr, label_ar, icon, sort_order, *, parent=None):
    return {
        "parent": parent,
        "label_en": label_en,
        "label_fr": label_fr,
        "label_ar": label_ar,
        "icon": icon,
        "sort_order": sort_order,
        "active": True,
        "requires_approval": False,
        "blocked_destination_countries": [],
    }


def seed_categories(apps, schema_editor):
    del schema_editor
    ParcelCategory = apps.get_model("parcels", "ParcelCategory")
    for key, label_en, label_fr, label_ar, icon, sort_order, children in SEED:
        parent, _ = ParcelCategory.objects.get_or_create(
            key=key,
            defaults=_row_defaults(label_en, label_fr, label_ar, icon, sort_order),
        )
        for child_key, c_en, c_fr, c_ar, c_icon, c_order in children:
            ParcelCategory.objects.get_or_create(
                key=child_key,
                defaults=_row_defaults(
                    c_en, c_fr, c_ar, c_icon, c_order, parent=parent
                ),
            )


def unseed_categories(apps, schema_editor):
    del schema_editor
    ParcelCategory = apps.get_model("parcels", "ParcelCategory")
    child_keys = [child[0] for row in SEED for child in row[6]]
    ParcelCategory.objects.filter(parent__isnull=False, key__in=child_keys).delete()
    ParcelCategory.objects.filter(key__in=[row[0] for row in SEED]).delete()


class Migration(migrations.Migration):

    dependencies = [
        ("parcels", "0019_deliveryrequest_products_and_more"),
    ]

    operations = [
        migrations.RunPython(seed_categories, unseed_categories),
    ]
