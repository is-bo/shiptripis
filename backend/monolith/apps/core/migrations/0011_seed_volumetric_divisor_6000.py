"""Price a parcel's size at 6,000 cm³ per kg.

The owner decided on 2026-12-02 that the volumetric divisor becomes 6,000
instead of 5,000. Travelers' per-kg prices sit far above Wassla's own weight
rate, so a parcel's size multiplies into the minimum quickly, and luggage
space is often flexible (a soft bag takes what a rigid box would not). The
divisor is a console setting and can be tuned later; like every commercial
input it arrives as a new immutable revision and binds future quotes only.
Nothing here rewrites a settled price.
"""

from copy import deepcopy

from django.db import migrations
from django.db.models import Max
from django.utils import timezone


PRICING_VERSION = "v1-s2-size-pricing-1"

VOLUMETRIC_DIVISOR = 6000


def seed_divisor(apps, schema_editor):
    del schema_editor
    BusinessSettingsVersion = apps.get_model("core", "BusinessSettingsVersion")
    active = BusinessSettingsVersion.objects.filter(status="active").first()
    if active is None:
        raise RuntimeError("S2 pricing needs an active business settings version.")

    policy = deepcopy(active.policy)
    pricing = policy.get("pricing")
    if not isinstance(pricing, dict):
        raise RuntimeError("The active business settings have no pricing policy.")
    pricing["volumetric_divisor"] = VOLUMETRIC_DIVISOR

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


def unseed_divisor(apps, schema_editor):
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
        # A later operator-owned revision inherits this pricing marker or has
        # replaced it. Never retire or overwrite that historical owner action.
        return
    created.status = "retired"
    created.save(update_fields=["status"])
    previous = (
        BusinessSettingsVersion.objects.filter(version__lt=created.version)
        .order_by("-version")
        .first()
    )
    if previous is not None:
        previous.status = "active"
        previous.activated_at = timezone.now()
        previous.save(update_fields=["status", "activated_at"])


class Migration(migrations.Migration):
    dependencies = [("core", "0010_seed_j2_boost_commission")]

    operations = [migrations.RunPython(seed_divisor, unseed_divisor)]
