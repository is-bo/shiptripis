from importlib import import_module

from django.apps import apps as django_apps
from django.test import TestCase
from django.core.exceptions import ValidationError

from apps.core.business_settings import (
    activate_business_settings,
    calculate_offer_economics,
    get_active_business_settings,
)
from apps.core.models import BusinessSettingsVersion

#: The largest Boost of 2026-12-23, seeded last; unwound first.
BOOST_LIMIT = import_module("apps.core.migrations.0014_seed_boost_limit")
REFUND_POLICY = import_module(
    "apps.core.migrations.0012_seed_refund_policy_2026_12_03"
)


class BusinessSettingsTests(TestCase):
    def test_the_active_revision_is_the_latest_seeded_one(self):
        """Each phase adds a revision; exactly one is ever active."""

        active = get_active_business_settings()
        latest = BusinessSettingsVersion.objects.order_by("-version").first()

        assert active.pk == latest.pk
        assert BusinessSettingsVersion.objects.filter(status="active").count() == 1

    def test_seeded_revision_and_minor_unit_rounding(self):
        active = get_active_business_settings()

        assert active.version == 10
        # The last seed is the largest Boost of 2026-12-23; S2's 6,000 cm³ per
        # kg divisor and the refund policy of 2026-12-03 are still carried by it.
        assert active.pricing_version == "v1-boost-limit-2026-12-23"
        assert active.policy["boost"]["maximum_intent_eur_cents"] == 50_000
        assert active.policy["pricing"]["volumetric_divisor"] == 6_000
        assert active.policy["cancellation"]["sender_late_compensation_bps"] == 2_500
        assert (
            active.policy["cancellation"]["sender_late_compensation_cap_eur_cents"]
            == 1_500
        )
        assert active.policy["cancellation"]["sender_late_platform_fee_bps"] == 10_000
        # J2 adds its own commercial inputs without rewriting the seeded keys
        # of the removed paid boost, which stay until the approved cleanup.
        assert active.policy["boost"]["commission_rate_bps"] == 2_500
        assert active.policy["boost"]["minimum_intent_eur_cents"] == 100
        assert active.policy["payments"]["posting_deposit"]["chosen_min_eur_cents"] == (
            300
        )
        assert active.policy["boost"]["minimum_amount_eur_cents"] == 500
        assert active.policy["boost"]["traveler_share_bps"] == 7_500
        assert active.canonical_currency == "EUR"
        assert active.policy["payments"]["providers"] == {
            "stripe_enabled": False,
            "chargily_enabled": False,
            "mock_enabled": False,
        }
        assert active.policy["payments"]["chargily"]["new_checkouts_enabled"] is False
        assert calculate_offer_economics(101, active) == {
            "traveler_reward_minor": 101,
            "commission_rate_bps": 2500,
            "platform_fee_minor": 26,
            "sender_total_minor": 127,
        }

    def test_activation_retires_previous_revision(self):
        previous = get_active_business_settings()
        second = BusinessSettingsVersion.objects.create(
            version=previous.version + 1,
            commission_rate_bps=1800,
            pricing_version="v1.1",
            policy={"experiment": "lower_fee"},
        )

        activated = activate_business_settings(second)

        assert activated.status == BusinessSettingsVersion.Status.ACTIVE
        assert get_active_business_settings().pk == second.pk
        assert BusinessSettingsVersion.objects.get(pk=previous.pk).status == (
            BusinessSettingsVersion.Status.RETIRED
        )

    def test_boost_seed_reverse_never_clobbers_a_later_operator_revision(self):
        economics = import_module("apps.core.migrations.0009_seed_boost_economics")
        seeded = get_active_business_settings()
        later = BusinessSettingsVersion.objects.create(
            version=seeded.version + 1,
            commission_rate_bps=seeded.commission_rate_bps,
            pricing_version="operator-boost-adjustment",
            policy=seeded.policy,
        )
        activate_business_settings(later)

        economics.unseed_boost_economics(django_apps, None)

        assert get_active_business_settings().pk == later.pk
        assert BusinessSettingsVersion.objects.get(pk=seeded.pk).status == (
            BusinessSettingsVersion.Status.RETIRED
        )

    def test_j2_seed_reverse_never_clobbers_a_later_operator_revision(self):
        """J2's reverse steps aside for an owner's own later revision.

        Rolling a seed back is a developer action; activating a revision is a
        business one. If someone has since activated their own, the reverse
        leaves it alone rather than handing the platform back to a pricing the
        owner has already moved on from.
        """

        j2 = import_module("apps.core.migrations.0010_seed_j2_boost_commission")
        s2 = import_module(
            "apps.core.migrations.0011_seed_volumetric_divisor_6000"
        )
        BOOST_LIMIT.unseed_boost_limit(django_apps, None)
        REFUND_POLICY.unseed_refund_policy(django_apps, None)
        s2.unseed_divisor(django_apps, None)
        seeded = get_active_business_settings()
        assert seeded.pricing_version == "v1-j2-boost-reward-1"
        latest = BusinessSettingsVersion.objects.order_by("-version").first()
        later = BusinessSettingsVersion.objects.create(
            version=latest.version + 1,
            commission_rate_bps=seeded.commission_rate_bps,
            pricing_version="operator-j2-adjustment",
            policy=seeded.policy,
        )
        activate_business_settings(later)

        j2.unseed_j2(django_apps, None)

        assert get_active_business_settings().pk == later.pk
        assert BusinessSettingsVersion.objects.filter(status="active").count() == 1

    def test_refund_policy_seed_reverse_never_clobbers_a_later_operator_revision(self):
        """The 2026-12-03 refund policy reverse steps aside for the owner.

        A later revision that copies the same policy carries the same
        cancellation values; the reverse must recognise it as a copy and leave
        the active chain alone.
        """

        seeded = get_active_business_settings()
        later = BusinessSettingsVersion.objects.create(
            version=seeded.version + 1,
            commission_rate_bps=seeded.commission_rate_bps,
            pricing_version=seeded.pricing_version,
            policy=seeded.policy,
        )
        activate_business_settings(later)

        BOOST_LIMIT.unseed_boost_limit(django_apps, None)
        REFUND_POLICY.unseed_refund_policy(django_apps, None)

        assert get_active_business_settings().pk == later.pk
        assert BusinessSettingsVersion.objects.filter(status="active").count() == 1

    def test_boost_limit_seed_reverse_restores_the_previous_revision(self):
        seeded = get_active_business_settings()
        BOOST_LIMIT.unseed_boost_limit(django_apps, None)
        active = get_active_business_settings()
        assert active.version == seeded.version - 1
        assert active.policy["boost"]["maximum_intent_eur_cents"] == 100_000_000

    def test_revisions_are_append_only(self):
        active = get_active_business_settings()

        with self.assertRaises(ValidationError):
            active.delete()

        assert BusinessSettingsVersion.objects.filter(pk=active.pk).exists()

    def test_phase2_seed_reverse_forward_roundtrip_is_non_destructive(self):
        prelaunch = import_module(
            "apps.core.migrations.0008_seed_prelaunch_provider_settings"
        )
        economics = import_module("apps.core.migrations.0009_seed_boost_economics")
        j2 = import_module("apps.core.migrations.0010_seed_j2_boost_commission")
        s2 = import_module(
            "apps.core.migrations.0011_seed_volumetric_divisor_6000"
        )
        phase4 = import_module(
            "apps.core.migrations.0006_seed_phase4_business_settings"
        )
        phase3 = import_module("apps.core.migrations.0005_seed_phase3_payment_settings")
        migration = import_module(
            "apps.core.migrations.0004_seed_phase2_business_settings"
        )

        # Migrations unwind newest first: the Boost limit, the refund policy, S2, J2,
        # Boost economics, pre-launch, Phase 4, then Phase 3.
        BOOST_LIMIT.unseed_boost_limit(django_apps, None)
        REFUND_POLICY.unseed_refund_policy(django_apps, None)
        s2.unseed_divisor(django_apps, None)
        j2.unseed_j2(django_apps, None)
        economics.unseed_boost_economics(django_apps, None)
        prelaunch.unseed_prelaunch_provider_settings(django_apps, None)
        phase4.unseed_phase4_business_settings(django_apps, None)
        phase3.unseed_phase3_payment_settings(django_apps, None)
        migration.unseed_phase2_business_settings(django_apps, None)
        assert BusinessSettingsVersion.objects.get(version=1).status == (
            BusinessSettingsVersion.Status.ACTIVE
        )
        assert BusinessSettingsVersion.objects.get(version=2).status == (
            BusinessSettingsVersion.Status.RETIRED
        )

        migration.seed_phase2_business_settings(django_apps, None)
        assert BusinessSettingsVersion.objects.get(version=2).status == (
            BusinessSettingsVersion.Status.ACTIVE
        )
        assert BusinessSettingsVersion.objects.get(version=1).status == (
            BusinessSettingsVersion.Status.RETIRED
        )

        phase3.seed_phase3_payment_settings(django_apps, None)
        assert BusinessSettingsVersion.objects.get(version=3).status == (
            BusinessSettingsVersion.Status.ACTIVE
        )

        phase4.seed_phase4_business_settings(django_apps, None)
        prelaunch.seed_prelaunch_provider_settings(django_apps, None)
        economics.seed_boost_economics(django_apps, None)
        j2.seed_j2(django_apps, None)
        s2.seed_divisor(django_apps, None)
        REFUND_POLICY.seed_refund_policy(django_apps, None)
        BOOST_LIMIT.seed_boost_limit(django_apps, None)
        # Re-seeding appends rather than reusing: Boost economics, J2, S2,
        # the refund policy and the Boost limit each add a revision on the way back
        # up, so the chain lands past where it started. Nothing was rewritten.
        assert get_active_business_settings().version == 15

    def test_phase3_seed_reverse_forward_roundtrip_is_non_destructive(self):
        """Rolling the payment revision back hands activation to Phase 2."""

        prelaunch = import_module(
            "apps.core.migrations.0008_seed_prelaunch_provider_settings"
        )
        economics = import_module("apps.core.migrations.0009_seed_boost_economics")
        j2 = import_module("apps.core.migrations.0010_seed_j2_boost_commission")
        s2 = import_module(
            "apps.core.migrations.0011_seed_volumetric_divisor_6000"
        )
        phase4 = import_module(
            "apps.core.migrations.0006_seed_phase4_business_settings"
        )
        phase3 = import_module("apps.core.migrations.0005_seed_phase3_payment_settings")

        BOOST_LIMIT.unseed_boost_limit(django_apps, None)
        REFUND_POLICY.unseed_refund_policy(django_apps, None)
        s2.unseed_divisor(django_apps, None)
        j2.unseed_j2(django_apps, None)
        economics.unseed_boost_economics(django_apps, None)
        prelaunch.unseed_prelaunch_provider_settings(django_apps, None)
        phase4.unseed_phase4_business_settings(django_apps, None)
        phase3.unseed_phase3_payment_settings(django_apps, None)

        assert BusinessSettingsVersion.objects.get(version=2).status == (
            BusinessSettingsVersion.Status.ACTIVE
        )
        # The revision is retired, never deleted: Offers and Orders point at it.
        assert BusinessSettingsVersion.objects.get(version=3).status == (
            BusinessSettingsVersion.Status.RETIRED
        )
        assert BusinessSettingsVersion.objects.filter(status="active").count() == 1

        phase3.seed_phase3_payment_settings(django_apps, None)

        assert get_active_business_settings().version == 3
        assert BusinessSettingsVersion.objects.filter(status="active").count() == 1

        phase4.seed_phase4_business_settings(django_apps, None)
        prelaunch.seed_prelaunch_provider_settings(django_apps, None)
        economics.seed_boost_economics(django_apps, None)
        j2.seed_j2(django_apps, None)
        s2.seed_divisor(django_apps, None)
        REFUND_POLICY.seed_refund_policy(django_apps, None)
        BOOST_LIMIT.seed_boost_limit(django_apps, None)
        # Re-seeding appends rather than reusing: Boost economics, J2, S2,
        # the refund policy and the Boost limit each add a revision on the way back
        # up, so the chain lands past where it started. Nothing was rewritten.
        assert get_active_business_settings().version == 15

    def test_phase3_seed_rejects_a_conflicting_existing_version_three(self):
        phase3 = import_module("apps.core.migrations.0005_seed_phase3_payment_settings")
        BusinessSettingsVersion.objects.filter(version=3).update(
            pricing_version="unrelated-production-v3"
        )

        with self.assertRaisesMessage(
            RuntimeError,
            "incompatible immutable fields: pricing_version",
        ):
            phase3.seed_phase3_payment_settings(django_apps, None)

    def test_phase2_seed_rejects_a_conflicting_existing_version_two(self):
        migration = import_module(
            "apps.core.migrations.0004_seed_phase2_business_settings"
        )
        BusinessSettingsVersion.objects.filter(version=2).update(
            pricing_version="unrelated-production-v2"
        )

        with self.assertRaisesMessage(
            RuntimeError,
            "incompatible immutable fields: pricing_version",
        ):
            migration.seed_phase2_business_settings(django_apps, None)

    def test_phase4_seed_reverse_forward_roundtrip_is_non_destructive(self):
        """Rolling the lifecycle revision back hands activation to Phase 3.

        That is the degradation Phase 4 is designed for: an older revision can
        still take payments, and every Phase 4 endpoint fails closed until a
        revision carrying the lifecycle policy is active again.
        """

        prelaunch = import_module(
            "apps.core.migrations.0008_seed_prelaunch_provider_settings"
        )
        economics = import_module("apps.core.migrations.0009_seed_boost_economics")
        j2 = import_module("apps.core.migrations.0010_seed_j2_boost_commission")
        s2 = import_module(
            "apps.core.migrations.0011_seed_volumetric_divisor_6000"
        )
        phase4 = import_module(
            "apps.core.migrations.0006_seed_phase4_business_settings"
        )

        BOOST_LIMIT.unseed_boost_limit(django_apps, None)
        REFUND_POLICY.unseed_refund_policy(django_apps, None)
        s2.unseed_divisor(django_apps, None)
        j2.unseed_j2(django_apps, None)
        economics.unseed_boost_economics(django_apps, None)
        prelaunch.unseed_prelaunch_provider_settings(django_apps, None)
        phase4.unseed_phase4_business_settings(django_apps, None)

        assert get_active_business_settings().version == 3
        # Retired, never deleted: Deals point at it.
        assert BusinessSettingsVersion.objects.get(version=4).status == (
            BusinessSettingsVersion.Status.RETIRED
        )
        assert BusinessSettingsVersion.objects.filter(status="active").count() == 1

        phase4.seed_phase4_business_settings(django_apps, None)
        prelaunch.seed_prelaunch_provider_settings(django_apps, None)
        economics.seed_boost_economics(django_apps, None)
        j2.seed_j2(django_apps, None)
        s2.seed_divisor(django_apps, None)
        REFUND_POLICY.seed_refund_policy(django_apps, None)
        BOOST_LIMIT.seed_boost_limit(django_apps, None)

        assert get_active_business_settings().version == 15
        assert BusinessSettingsVersion.objects.filter(status="active").count() == 1

    def test_phase4_seed_rejects_a_conflicting_existing_version_four(self):
        phase4 = import_module(
            "apps.core.migrations.0006_seed_phase4_business_settings"
        )
        BusinessSettingsVersion.objects.filter(version=4).update(
            pricing_version="unrelated-production-v4"
        )

        with self.assertRaisesMessage(
            RuntimeError,
            "incompatible immutable fields: pricing_version",
        ):
            phase4.seed_phase4_business_settings(django_apps, None)

    def test_prelaunch_seed_reverse_forward_roundtrip_is_non_destructive(self):
        prelaunch = import_module(
            "apps.core.migrations.0008_seed_prelaunch_provider_settings"
        )
        economics = import_module("apps.core.migrations.0009_seed_boost_economics")
        j2 = import_module("apps.core.migrations.0010_seed_j2_boost_commission")
        s2 = import_module(
            "apps.core.migrations.0011_seed_volumetric_divisor_6000"
        )

        BOOST_LIMIT.unseed_boost_limit(django_apps, None)
        REFUND_POLICY.unseed_refund_policy(django_apps, None)
        s2.unseed_divisor(django_apps, None)
        j2.unseed_j2(django_apps, None)
        economics.unseed_boost_economics(django_apps, None)
        prelaunch.unseed_prelaunch_provider_settings(django_apps, None)
        assert get_active_business_settings().version == 4
        assert BusinessSettingsVersion.objects.get(version=5).status == (
            BusinessSettingsVersion.Status.RETIRED
        )

        prelaunch.seed_prelaunch_provider_settings(django_apps, None)
        economics.seed_boost_economics(django_apps, None)
        j2.seed_j2(django_apps, None)
        s2.seed_divisor(django_apps, None)
        REFUND_POLICY.seed_refund_policy(django_apps, None)
        BOOST_LIMIT.seed_boost_limit(django_apps, None)
        # Re-seeding appends rather than reusing: Boost economics, J2, S2,
        # the refund policy and the Boost limit each add a revision on the way back
        # up, so the chain lands past where it started. Nothing was rewritten.
        assert get_active_business_settings().version == 15
        assert BusinessSettingsVersion.objects.filter(status="active").count() == 1

    def test_prelaunch_seed_rejects_a_conflicting_existing_version_five(self):
        prelaunch = import_module(
            "apps.core.migrations.0008_seed_prelaunch_provider_settings"
        )
        BusinessSettingsVersion.objects.filter(version=5).update(
            pricing_version="unrelated-production-v5"
        )

        with self.assertRaisesMessage(
            RuntimeError,
            "incompatible immutable fields: pricing_version",
        ):
            prelaunch.seed_prelaunch_provider_settings(django_apps, None)
