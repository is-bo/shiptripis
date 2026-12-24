from __future__ import annotations

from django.db import transaction
from django.utils import timezone

from .models import BusinessSettingsVersion
from .prepared import prepared_read
from .retention_policy import parse_retention_days


class NoActiveBusinessSettings(RuntimeError):
    """No activated settings row exists; every priced write must fail closed."""

    code = "business_settings_unavailable"


@prepared_read
def _active_settings():
    return BusinessSettingsVersion.objects.filter(
        status=BusinessSettingsVersion.Status.ACTIVE
    )


def get_active_business_settings() -> BusinessSettingsVersion:
    active = _active_settings()[:1]
    if not active:
        raise NoActiveBusinessSettings("No active business settings version exists.")
    return active[0]


def business_settings_in(cache: dict) -> BusinessSettingsVersion:
    """The active settings, read once per response into `cache` (a serializer context)."""

    if "business_settings" not in cache:
        cache["business_settings"] = get_active_business_settings()
    return cache["business_settings"]


@transaction.atomic
def activate_business_settings(
    settings_version: BusinessSettingsVersion,
) -> BusinessSettingsVersion:
    """Activate one immutable revision while serializing concurrent changes."""

    candidate = BusinessSettingsVersion.objects.select_for_update(no_key=True).get(
        pk=settings_version.pk
    )
    if candidate.status == BusinessSettingsVersion.Status.RETIRED:
        raise ValueError("A retired business settings version cannot be reactivated.")

    # Commercial configuration must not be able to reduce pre-funding location
    # privacy as a side effect. Imported lazily so `apps.core` keeps no
    # import-time dependency on the matching app.
    from apps.matching.policy import (  # noqa: WPS433 (deliberate late import)
        assert_pricing_bands_preserve_location_privacy,
    )

    assert_pricing_bands_preserve_location_privacy(candidate.policy)
    parse_retention_days(candidate.policy)

    now = timezone.now()
    BusinessSettingsVersion.objects.select_for_update(no_key=True).filter(
        status=BusinessSettingsVersion.Status.ACTIVE
    ).exclude(pk=candidate.pk).update(
        status=BusinessSettingsVersion.Status.RETIRED
    )
    if candidate.status != BusinessSettingsVersion.Status.ACTIVE:
        candidate.status = BusinessSettingsVersion.Status.ACTIVE
        candidate.activated_at = now
        candidate.save(update_fields=["status", "activated_at"])
    # Spec 20.8: turning the AI helper off stops every key at once, whichever
    # path activated the revision. Imported lazily, like the check above.
    from apps.admin_helper.keys import stop_keys_if_switched_off  # noqa: WPS433

    stop_keys_if_switched_off(candidate)
    return candidate


def calculate_offer_economics(
    traveler_reward_eur_cents: int,
    settings_version: BusinessSettingsVersion,
) -> dict[str, int]:
    if traveler_reward_eur_cents <= 0:
        raise ValueError("Traveler reward must be positive.")
    commission_bps = settings_version.commission_rate_bps
    platform_fee = (
        traveler_reward_eur_cents * commission_bps + 9_999
    ) // 10_000
    return {
        "traveler_reward_minor": traveler_reward_eur_cents,
        "commission_rate_bps": commission_bps,
        "platform_fee_minor": platform_fee,
        "sender_total_minor": traveler_reward_eur_cents + platform_fee,
    }
