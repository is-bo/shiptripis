"""Only an audited, confirmed change to current settings may change cleanup dates."""

from django.test import TestCase

from apps.admin_helper.tests.world import make_staff
from apps.core.business_settings import (
    activate_business_settings,
    get_active_business_settings,
)
from apps.core.models import BusinessSettingsVersion
from apps.core.retention_policy import (
    MAX_RETENTION_DAYS,
    InvalidRetentionPolicy,
    parse_retention_days,
    retention_days,
)

from ..models import AdminAuditLog
from ..permissions import AdminRole
from .test_phase8d_console import UNHASHED_STATIC
from .two_step_helpers import staff_login

PERIODS = {"delivery_media": 120, "chat": 150, "payment_evidence": 180, "contacts": 90}
DEFAULTS = dict.fromkeys(PERIODS, 90)


@UNHASHED_STATIC
class RetentionSettingsTests(TestCase):
    def setUp(self):
        self.owner = make_staff("retention@example.test", AdminRole.SUPER_ADMIN)
        staff_login(self.client, self.owner)
        self.active = get_active_business_settings()
        self.form = {
            "action": "retention",
            "expected_version": self.active.version,
            **PERIODS,
            "reason": "Approved retention schedule",
            "confirm": "on",
        }

    def post_api(self, policy, expected_version=None):
        return self.client.post(
            "/api/admin/settings",
            {
                "activate": True,
                "expected_version": expected_version or get_active_business_settings().version,
                "commission_rate_bps": self.active.commission_rate_bps,
                "pricing_version": self.active.pricing_version,
                "policy": policy,
                "reason": "Policy update",
            },
            content_type="application/json",
        )

    def test_save_records_effective_defaults_and_only_changes_retention(self):
        assert retention_days() == DEFAULTS
        page = self.client.get("/admin/settings/?section=retention")
        self.assertContains(page, "Data retention")
        self.assertContains(page, "Open cases and active holds prevent deletion")
        assert page.context["retention_form"].initial == {
            "expected_version": self.active.version,
            **DEFAULTS,
        }
        response = self.client.post("/admin/settings/", self.form)
        assert response.status_code == 302
        assert response.url == "/admin/settings/?section=retention"
        assert retention_days() == PERIODS
        current = get_active_business_settings()
        assert current.policy == {**self.active.policy, "retention_days": PERIODS}
        assert current.commission_rate_bps == self.active.commission_rate_bps
        audit = AdminAuditLog.objects.get(action="settings.version_created")
        assert audit.actor == self.owner
        assert audit.reason == self.form["reason"]
        assert audit.before == {"retention_days": DEFAULTS}
        assert audit.after == {"version": current.version, "retention_days": PERIODS}

    def test_old_form_and_old_api_payload_cannot_overwrite_new_periods(self):
        assert self.client.post("/admin/settings/", self.form).status_code == 302
        stale = self.client.post("/admin/settings/", {**self.form, "contacts": 104})
        self.assertContains(stale, "Settings changed. Reload")
        for policy in (
            self.active.policy,
            {**self.active.policy, "retention_days": DEFAULTS},
        ):
            self.assertContains(
                self.post_api(policy), "Confirm retention changes", status_code=400
            )
        self.assertContains(
            self.post_api(
                get_active_business_settings().policy, expected_version=self.active.version
            ),
            "expected_version",
            status_code=400,
        )
        assert retention_days() == PERIODS
        assert (
            AdminAuditLog.objects.filter(action="settings.version_created").count() == 1
        )

    def test_reason_confirmation_valid_days_and_staff_authority_required(self):
        for field, value in (
            ("reason", " "),
            ("confirm", ""),
            ("expected_version", ""),
            ("chat", -1),
            ("payment_evidence", 0),
            ("contacts", "1.5"),
            ("delivery_media", MAX_RETENTION_DAYS + 1),
        ):
            response = self.client.post("/admin/settings/", {**self.form, field: value})
            assert field in response.context["retention_form"].errors
        staff_login(self.client, make_staff("support@example.test", AdminRole.SUPPORT))
        assert self.client.post("/admin/settings/", self.form).status_code == 403
        assert self.post_api(self.active.policy).status_code == 403
        assert get_active_business_settings() == self.active
        assert not AdminAuditLog.objects.filter(
            action="settings.version_created"
        ).exists()

    def test_all_periods_enforce_90_through_36500_days_on_every_write_path(self):
        for field in PERIODS:
            for value in (89, 36_501):
                periods = {**PERIODS, field: value}
                policy = {**self.active.policy, "retention_days": periods}
                response = self.client.post("/admin/settings/", {**self.form, **periods})
                assert field in response.context["retention_form"].errors
                self.assertContains(self.post_api(policy), "retention_policy_unavailable", status_code=400)
                draft = BusinessSettingsVersion.objects.create(
                    version=BusinessSettingsVersion.objects.count() + self.active.version, policy=policy
                )
                with self.assertRaises(InvalidRetentionPolicy):
                    activate_business_settings(draft)
                assert get_active_business_settings() == self.active
        for value in (90, 36_500):
            periods = dict.fromkeys(PERIODS, value)
            assert parse_retention_days({"retention_days": periods}) == periods
            data = {**self.form, **periods, "expected_version": get_active_business_settings().version}
            assert self.client.post("/admin/settings/", data).status_code == 302
            assert retention_days() == periods

    def test_strict_reader_refuses_unknown_missing_and_non_integer_values(self):
        for invalid in (None, {}, [], {"chat": 90}, {**PERIODS, "id_photos": 90}):
            with self.assertRaises(InvalidRetentionPolicy):
                parse_retention_days({"retention_days": invalid})
        for value in (True, False, "1", 1.0, "90", 90.0, None, 0, -1, 89, MAX_RETENTION_DAYS + 1):
            with self.assertRaises(InvalidRetentionPolicy):
                parse_retention_days({"retention_days": {**PERIODS, "chat": value}})

    def test_invalid_revision_cannot_be_saved_or_activated_and_read_fails_closed(self):
        broken = {**self.active.policy, "retention_days": {**PERIODS, "chat": True}}
        self.assertContains(
            self.post_api(broken), "retention_policy_unavailable", status_code=400
        )
        draft = BusinessSettingsVersion.objects.create(
            version=self.active.version + 1, policy=broken
        )
        with self.assertRaises(InvalidRetentionPolicy):
            activate_business_settings(draft)
        assert get_active_business_settings() == self.active
        BusinessSettingsVersion.objects.filter(pk=self.active.pk).update(policy=broken)
        with self.assertRaises(InvalidRetentionPolicy):
            retention_days()
        self.assertContains(
            self.client.get("/admin/settings/?section=retention"),
            "The current periods are invalid",
        )
        assert self.client.post("/admin/settings/", self.form).status_code == 302
        assert retention_days() == PERIODS
