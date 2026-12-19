"""Restore the parcel category catalogue a freshly migrated database has.

`TransactionTestCase` truncates `parcels_category`, so re-run the
migration's own seed function against the live registry instead of restating
the rows.
"""

from __future__ import annotations

from importlib import import_module

from django.apps import apps as registry


def seed_parcel_categories() -> None:
    import_module(
        "apps.parcels.migrations.0020_seed_parcel_categories"
    ).seed_categories(registry, None)
    import_module(
        "apps.parcels.migrations.0022_inherit_category_approval"
    ).inherit_seeded_children(registry, None)
    import_module(
        "apps.parcels.migrations.0023_category_weight_and_proof"
    ).mark_documents_envelope(registry, None)
