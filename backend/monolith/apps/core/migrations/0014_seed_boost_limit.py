"""Seed a sensible largest Boost as a new revision.

J2 seeded EUR 1,000,000, which caught no typing mistake at all. The owner asked
on 2026-12-23 for a sensible limit: EUR 500 of extra reward on one parcel.

Like every commercial input this arrives as a new immutable revision, copied
from whichever revision is active. A Boost already paid keeps its amount; the
limit is read when a Boost is chosen or raised.
"""

from copy import deepcopy

from django.db import migrations
from django.db.models import Max
from django.utils import timezone


#: A marker of its own: the reverse finds its row by it.
PRICING_VERSION = "v1-boost-limit-2026-12-23"
BOOST_MAXIMUM_INTENT_EUR_CENTS = 50_000


def seed_boost_limit(apps, schema_editor):
    del schema_editor
    BusinessSettingsVersion = apps.get_model("core", "BusinessSettingsVersion")
    active = BusinessSettingsVersion.objects.filter(status="active").first()
    if active is None:
        raise RuntimeError("The Boost limit needs an active business settings version.")

    policy = deepcopy(active.policy)
    boost = policy.get("boost")
    if not isinstance(boost, dict):
        raise RuntimeError("The active business settings have no boost policy.")
    boost["maximum_intent_eur_cents"] = BOOST_MAXIMUM_INTENT_EUR_CENTS

    latest = (
        BusinessSettingsVersion.objects.aggregate(value=Max("version"))["value"] or 0
    )
    BusinessSettingsVersion.objects.filter(status="active").update(status="retired")
    BusinessSettingsVersion.objects.create(
        version=latest + 1,
        status="active",
        canonical_currency=active.canonical_currency,
        commission_rate_bps=active.commission_rate_bps,
        pricing_version=PRICING_VERSION,
        policy=policy,
        activated_at=timezone.now(),
        created_by=None,
    )


def unseed_boost_limit(apps, schema_editor):
    del schema_editor
    BusinessSettingsVersion = apps.get_model("core", "BusinessSettingsVersion")
    created = (
        BusinessSettingsVersion.objects.filter(
            pricing_version=PRICING_VERSION, created_by__isnull=True
        )
        .order_by("-version")
        .first()
    )
    if created is None or created.status != "active":
        # A later operator-owned revision is active. Never retire it.
        return
    previous = (
        BusinessSettingsVersion.objects.filter(version__lt=created.version)
        .order_by("-version")
        .first()
    )
    if previous is not None and previous.pricing_version == PRICING_VERSION:
        # A later revision copied the row this migration made: it is the owner's.
        return
    created.status = "retired"
    created.save(update_fields=["status"])
    if previous is not None:
        previous.status = "active"
        previous.activated_at = timezone.now()
        previous.save(update_fields=["status", "activated_at"])


class Migration(migrations.Migration):
    dependencies = [("core", "0013_case_retention")]

    operations = [migrations.RunPython(seed_boost_limit, unseed_boost_limit)]
