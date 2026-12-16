"""Switch manual euro payouts on, as a new business settings revision.

Ismail's decision of 2026-12-16: travelers whose bank is in the United Arab
Emirates, Türkiye, China, Qatar, Saudi Arabia, Morocco or Tunisia are paid in
euros by hand. `payments.payout.manual_eur_enabled` reads False when absent, so
the switch arrives here, copied from whichever revision is active, like every
other policy input.
"""

from copy import deepcopy

from django.db import migrations
from django.db.models import Max
from django.utils import timezone


#: This seed's own marker; `apps.core.tests.business_settings_seed` reads the
#: last seed's marker as the "whole chain is present" check.
PRICING_VERSION = "v1-manual-eur-payouts-2026-12-16"


def seed_manual_eur(apps, schema_editor):
    del schema_editor
    BusinessSettingsVersion = apps.get_model("core", "BusinessSettingsVersion")
    active = BusinessSettingsVersion.objects.filter(status="active").first()
    if active is None:
        raise RuntimeError("Manual euro payouts need an active business settings version.")

    policy = deepcopy(active.policy)
    payout = (policy.get("payments") or {}).get("payout")
    if not isinstance(payout, dict):
        raise RuntimeError("The active business settings have no payout policy.")
    payout["manual_eur_enabled"] = True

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


def unseed_manual_eur(apps, schema_editor):
    del schema_editor
    BusinessSettingsVersion = apps.get_model("core", "BusinessSettingsVersion")
    created = BusinessSettingsVersion.objects.filter(
        created_by__isnull=True, pricing_version=PRICING_VERSION
    ).order_by("-version").first()
    if created is None or created.status != "active":
        # A later operator-owned revision is active. Never retire it.
        return
    previous = (
        BusinessSettingsVersion.objects.filter(version__lt=created.version)
        .order_by("-version")
        .first()
    )
    created.status = "retired"
    created.save(update_fields=["status"])
    if previous is not None:
        previous.status = "active"
        previous.activated_at = timezone.now()
        previous.save(update_fields=["status", "activated_at"])


class Migration(migrations.Migration):
    dependencies = [("core", "0013_case_retention")]

    operations = [migrations.RunPython(seed_manual_eur, unseed_manual_eur)]
