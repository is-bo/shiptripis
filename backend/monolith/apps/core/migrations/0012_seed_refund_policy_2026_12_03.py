"""Seed the owner's refund policy of 2026-12-03 as a new revision.

The owner fixed the money a late sender cancellation moves: the traveler gets
25% of the base reward (rounded up, Boost excluded) capped at EUR 15.00, and
Wassla keeps its base service fee, with everything else going back to the
sender. A sender no-show moves the same money; a traveler no-show, a dispute
decided for the sender or an unmatched request refunds in full, fee included.

Like every commercial input this arrives as a new immutable revision, copied
from whichever revision is active. It binds deals funded from now on: a deal
keeps the cancellation values frozen on it at funding, and nothing here
rewrites a settled deal.
"""

from copy import deepcopy

from django.db import migrations
from django.db.models import Max
from django.utils import timezone


#: A marker of its own. Every seed reverse finds its row by this marker, so a
#: later revision that copied an earlier seed's marker would shadow it and
#: break unwinding; `apps.core.tests.business_settings_seed` also reads the
#: last seed's marker as the "whole chain is present" check.
PRICING_VERSION = "v1-refund-policy-2026-12-03"

SEEDED_CANCELLATION = {
    "sender_late_compensation_bps": 2_500,
    "sender_late_compensation_cap_eur_cents": 1_500,
    "sender_late_platform_fee_bps": 10_000,
}


def _carries_seed(policy) -> bool:
    cancellation = (policy or {}).get("cancellation")
    return isinstance(cancellation, dict) and all(
        cancellation.get(key) == value
        for key, value in SEEDED_CANCELLATION.items()
    )


def seed_refund_policy(apps, schema_editor):
    del schema_editor
    BusinessSettingsVersion = apps.get_model("core", "BusinessSettingsVersion")
    active = BusinessSettingsVersion.objects.filter(status="active").first()
    if active is None:
        raise RuntimeError("The refund policy needs an active business settings version.")

    policy = deepcopy(active.policy)
    cancellation = policy.get("cancellation")
    if not isinstance(cancellation, dict):
        raise RuntimeError("The active business settings have no cancellation policy.")
    cancellation.update(SEEDED_CANCELLATION)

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


def unseed_refund_policy(apps, schema_editor):
    del schema_editor
    BusinessSettingsVersion = apps.get_model("core", "BusinessSettingsVersion")
    created = next(
        (
            candidate
            for candidate in BusinessSettingsVersion.objects.filter(
                pricing_version=PRICING_VERSION, created_by__isnull=True
            ).order_by("-version")
            if _carries_seed(candidate.policy)
        ),
        None,
    )
    if created is None or created.status != "active":
        # A later operator-owned revision is active. Never retire it.
        return
    previous = (
        BusinessSettingsVersion.objects.filter(version__lt=created.version)
        .order_by("-version")
        .first()
    )
    if previous is not None and _carries_seed(previous.policy):
        # A later revision copied these values from the row this migration
        # created: the copy is the owner's, so leave the chain alone.
        return
    created.status = "retired"
    created.save(update_fields=["status"])
    if previous is not None:
        previous.status = "active"
        previous.activated_at = timezone.now()
        previous.save(update_fields=["status", "activated_at"])


class Migration(migrations.Migration):
    dependencies = [("core", "0011_seed_volumetric_divisor_6000")]

    operations = [migrations.RunPython(seed_refund_policy, unseed_refund_policy)]
