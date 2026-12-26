"""Account ownership, readiness and onboarding security.

Three things are being defended here:

* one Traveler can never reach another's connected account, and no
  connected-account id supplied from outside this server is ever accepted;
* `ready` means every gate H0 named, not `details_submitted`;
* the setup page re-reads the account, never asserts success, and each signed
  state serves only the purpose it was signed for.
"""

from __future__ import annotations

import base64
import json
import time
from datetime import timedelta

from urllib.parse import parse_qs, urlparse

import pytest
from django.core.exceptions import ValidationError
from django.core.signing import TimestampSigner
from django.db.utils import IntegrityError
from django.test import override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.finance.models import (
    FinanceHold,
    PayoutMethodVersion,
    PayoutProviderOperation,
    StripePayoutAccount,
    TravelerPayoutMethod,
)
from apps.finance import payout_accounts as accounts
from apps.finance.payout_accounts import (
    STATE_OPEN,
    STATE_PAGE,
    ChangeConfirmationRequired,
    ConnectUnavailable,
    CountryUnsupported,
    SetupInProgress,
    ensure_account,
    evaluate_readiness,
    read_onboarding_state,
    refresh_account,
    resolve_state,
    setup_form_session,
    sign_onboarding_state,
    start_onboarding,
    state_ttl,
    stripe_setup_projection,
)
from apps.finance.payout_requirements import (
    account_requirements,
    guide_lines,
    payouts_paused_for_requirements,
    staff_requirements_summary,
)
from apps.finance.payout_profiles import set_preference
from apps.finance.providers.base import ProviderCheckoutRejected, ProviderError, ProviderUnavailable
from apps.finance.providers.stripe_connect import ConnectedAccountSnapshot
from .factories import make_user
from apps.admin_panel.tests.two_step_helpers import staff_login

PLATFORM = "acct_1TESTplatform"

H2 = dict(
    PAYOUT_PROFILES_ENABLED=True,
    STRIPE_CONNECT_ENABLED=True,
    STRIPE_CONNECT_EXPECTED_MODE="test",
    STRIPE_CONNECT_PLATFORM_ACCOUNT_ID=PLATFORM,
    STRIPE_CONNECT_API_VERSION="2026-03-25.dahlia",
    STRIPE_CONNECT_ALLOWED_COUNTRIES=["FR"],
    STRIPE_CONNECT_WEBHOOK_SECRET="whsec_connect_test",
    PAYMENTS_PUBLIC_BASE_URL="https://api.shiptrip.test",
    STRIPE_SECRET_KEY="sk_test_h2",
    STRIPE_PUBLISHABLE_KEY="pk_test_h2",
    PAYOUT_DATA_KEYRING=json.dumps({"k": base64.b64encode(b"e" * 32).decode()}),
    PAYOUT_DATA_ACTIVE_KEY_ID="k",
    PAYOUT_ACCOUNT_FINGERPRINT_KEY=base64.b64encode(b"f" * 32).decode(),
)


def snapshot(**overrides) -> ConnectedAccountSnapshot:
    """A brand-new connected account, before any onboarding."""

    fields = dict(
        account_id="acct_1TESTconnected",
        livemode=False,
        country="FR",
        default_currency="eur",
        details_submitted=False,
        payouts_enabled=False,
        charges_enabled=False,
        transfers_capability="pending",
        controller={
            "stripe_dashboard.type": "none",
            "requirement_collection": "application",
            "fees.payer": "application",
            "losses.payments": "application",
            "is_controller": True,
        },
        disabled_reason="requirements.past_due",
        requirement_codes=["external_account"],
        past_due_codes=[],
        pending_verification_codes=[],
        current_deadline=None,
        requirement_errors=(),
        future_requirement_codes=(),
        future_current_deadline=None,
        payout_schedule_interval="manual",
        eur_bank_account_id="",
        eur_bank_present=False,
        external_account_count=0,
        metadata={},
        request_id="req_1",
    )
    fields.update(overrides)
    return ConnectedAccountSnapshot(**fields)


def ready_snapshot(**overrides) -> ConnectedAccountSnapshot:
    """A fully onboarded account that every H0 gate accepts."""

    fields = dict(
        details_submitted=True,
        payouts_enabled=True,
        transfers_capability="active",
        disabled_reason="",
        requirement_codes=[],
        eur_bank_account_id="ba_1TESTbank",
        eur_bank_present=True,
        external_account_count=1,
    )
    fields.update(overrides)
    return snapshot(**fields)


class FakeGateway:
    """Scripted Connect adapter. Records what the domain asked it to do."""

    def __init__(self, *, create=None, retrieve=None, platform=PLATFORM):
        self._create = create or snapshot()
        self._retrieve = retrieve
        self._platform = platform
        self.calls = []

    def is_configured(self):
        return True

    def platform_identity(self):
        from apps.finance.providers.stripe_connect import (
            ConnectPlatformMismatch,
            PlatformIdentity,
        )

        self.calls.append(("platform_identity", None))
        if self._platform != PLATFORM:
            raise ConnectPlatformMismatch("wrong platform")
        return PlatformIdentity(
            account_id=self._platform, country="FR", default_currency="eur", mode="test"
        )

    def create_account(self, **kwargs):
        self.calls.append(("create_account", kwargs))
        if isinstance(self._create, Exception):
            raise self._create
        return self._create

    def retrieve_account(self, account_id):
        self.calls.append(("retrieve_account", account_id))
        result = self._retrieve if self._retrieve is not None else self._create
        if isinstance(result, Exception):
            raise result
        return result

    def find_account_by_metadata(self, **kwargs):
        self.calls.append(("find_account_by_metadata", kwargs))
        return getattr(self, "_found", [])

    def set_payout_schedule(self, *, account_id, interval="manual"):
        self.calls.append(("set_payout_schedule", (account_id, interval)))
        return self._create

    def create_setup_form_session(
        self, *, account_id, component="account_onboarding", collect_external_account=True
    ):
        from apps.finance.providers.stripe_connect import SetupFormSession

        self.calls.append(
            (
                "create_setup_form_session",
                {
                    "account_id": account_id,
                    "component": component,
                    "collect_external_account": collect_external_account,
                },
            )
        )
        return SetupFormSession(client_secret="accs_secret_x")


@pytest.fixture
def h2(db):
    from .factories import enable_test_chargily

    enable_test_chargily()
    with override_settings(**H2):
        yield


@pytest.fixture
def traveler(db, h2):
    user = make_user("h2-traveler@example.com", is_email_verified=True)
    set_preference(
        actor=user, currency="EUR", enabled=True, country="FR", expected_revision=0
    )
    return user


def method_of(user):
    return TravelerPayoutMethod.objects.get(traveler=user, method="stripe_connect")


def make_account(user, **overrides):
    fields = dict(
        traveler=user,
        platform_id=PLATFORM,
        provider_account_id="acct_1TESTconnected",
        provider_mode="test",
        declared_country="FR",
        verified_country="FR",
        default_currency="eur",
        creation_operation_key=f"fixture-{user.pk}-{overrides.get('provider_account_id', 'a')}",
        status="ready",
        transfers_status="active",
        payouts_enabled=True,
        details_submitted=True,
        eur_bank_present=True,
        external_account_id="ba_1TESTbank",
        payout_schedule_interval="manual",
        readiness_checked_at=timezone.now(),
        controller_summary={
            "stripe_dashboard.type": "none",
            "requirement_collection": "application",
            "fees.payer": "application",
            "losses.payments": "application",
            "is_controller": True,
        },
    )
    fields.update(overrides)
    if "setup_completed_at" not in overrides:
        fields["setup_completed_at"] = (
            fields["readiness_checked_at"] or timezone.now()
            if fields["status"] == "ready" and fields["details_submitted"]
            else None
        )
    return StripePayoutAccount.objects.create(**fields)


def bind_version(user, account):
    method = method_of(user)
    version = PayoutMethodVersion.objects.create(
        method=method,
        sequence=(method.versions.count() or 0) + 1,
        rail="stripe_transfer",
        currency="EUR",
        country="FR",
        stripe_account=account,
        policy_version="payout_profile_v1",
        consent_at=timezone.now(),
        created_by=user,
    )
    method.current_version = version
    method.save(update_fields=["current_version"])
    return method


# --------------------------------------------------------------------------
# Country eligibility
# --------------------------------------------------------------------------


class TestCountryEligibility:
    def test_algeria_is_never_an_eligible_stripe_eur_account_country(self, db, h2):
        user = make_user("h2-dz@example.com", is_email_verified=True)
        with pytest.raises(CountryUnsupported):
            set_preference(
                actor=user,
                currency="EUR",
                enabled=True,
                country="DZ",
                expected_revision=0,
            )

    def test_the_dz_refusal_names_the_dzd_rail_instead_of_failing_generically(
        self, db, h2
    ):
        user = make_user("h2-dz-api@example.com", is_email_verified=True)
        client = APIClient()
        client.force_authenticate(user)
        response = client.post(
            reverse("payout-methods"),
            {
                "currency": "EUR",
                "enabled": True,
                "country": "DZ",
                "expected_revision": 0,
                "consent_policy": "payout_profile_v1",
            },
            format="json",
        )
        assert response.status_code == 400
        assert response.json()["code"] == "payout_country_unsupported"
        assert response.json()["alternative"] == {"currency": "DZD", "rail": "manual"}

    def test_a_dz_traveler_still_has_the_dzd_setup_path(self, db, h2):
        user = make_user("h2-dz-alt@example.com", is_email_verified=True)
        method = set_preference(
            actor=user, currency="DZD", enabled=True, expected_revision=0
        )
        assert method.enabled and method.currency == "DZD"

    def test_a_country_outside_the_deployment_allowlist_is_refused(self, db, h2):
        user = make_user("h2-de@example.com", is_email_verified=True)
        with pytest.raises(CountryUnsupported):
            set_preference(
                actor=user,
                currency="EUR",
                enabled=True,
                country="DE",
                expected_revision=0,
            )

    def test_the_architecture_ceiling_bounds_the_deployment_list(self, db):
        with override_settings(**{**H2, "STRIPE_CONNECT_ALLOWED_COUNTRIES": ["MA", "FR"]}):
            assert accounts.allowed_countries() == ("FR",)


# --------------------------------------------------------------------------
# Readiness
# --------------------------------------------------------------------------


class TestReadiness:
    def test_a_brand_new_account_is_setup_required(self, db, h2, traveler):
        account = make_account(
            traveler,
            status="setup_required",
            transfers_status="unrequested",
            payouts_enabled=False,
            details_submitted=False,
            eur_bank_present=False,
            external_account_id="",
        )
        verdict = evaluate_readiness(account)
        assert (verdict.status, verdict.reason) == (
            "setup_required",
            "transfers_not_requested",
        )

    def test_readiness_never_checked_is_setup_required_not_ready(self, db, h2, traveler):
        account = make_account(traveler, readiness_checked_at=None)
        assert evaluate_readiness(account).status == "setup_required"

    def test_details_submitted_alone_is_not_ready(self, db, h2, traveler):
        account = make_account(
            traveler,
            details_submitted=True,
            transfers_status="pending",
            payouts_enabled=False,
            eur_bank_present=False,
            external_account_id="",
        )
        verdict = evaluate_readiness(account)
        assert verdict.ready is False
        assert verdict.status == "pending_review"

    @pytest.mark.parametrize(
        ("overrides", "expected_status", "expected_reason", "expected_ready", "expected_paused"),
        [
            (
                {"requirement_codes": ["individual.id_number"], "requirements_deadline": None},
                "ready",
                "",
                True,
                False,
            ),
            (
                {"requirement_codes": ["individual.id_number"], "requirements_deadline": "future"},
                "ready",
                "",
                True,
                False,
            ),
            (
                {"requirement_codes": ["individual.id_number"], "requirements_deadline": "past"},
                "setup_required",
                "requirements_due",
                False,
                True,
            ),
            (
                {"past_due_codes": ["individual.id_number"]},
                "setup_required",
                "requirements_past_due",
                False,
                True,
            ),
            (
                {
                    "payouts_enabled": False,
                    "requirement_codes": ["individual.id_number"],
                    "requirements_deadline": "future",
                },
                "setup_required",
                "requirements_due",
                False,
                True,
            ),
            (
                {"payouts_enabled": False, "requirement_codes": []},
                "pending_review",
                "payouts_not_enabled",
                False,
                False,
            ),
            (
                {"transfers_status": "inactive", "requirement_codes": ["individual.id_number"]},
                "setup_required",
                "transfers_inactive",
                False,
                True,
            ),
            (
                {"transfers_status": "inactive", "requirement_codes": []},
                "needs_attention",
                "transfers_inactive",
                False,
                False,
            ),
            (
                {"requirement_codes": ["external_account"], "requirements_deadline": None},
                "setup_required",
                "eur_bank_required",
                False,
                True,
            ),
            (
                {"requirement_codes": ["external_account"], "requirements_deadline": "future"},
                "setup_required",
                "eur_bank_required",
                False,
                True,
            ),
            (
                {
                    "requirement_codes": [],
                    "future_requirement_codes": ["individual.id_number"],
                    "future_requirements_deadline": "future",
                },
                "ready",
                "",
                True,
                False,
            ),
            (
                {
                    "requirement_codes": [],
                    "future_requirement_codes": ["individual.id_number"],
                    "future_requirements_deadline": "past",
                },
                "ready",
                "",
                True,
                False,
            ),
            (
                {"disabled_reason": "rejected.fraud", "past_due_codes": ["individual.id_number"]},
                "needs_attention",
                "account_disabled",
                False,
                False,
            ),
            (
                {"disabled_reason": "under_review", "requirement_codes": ["individual.id_number"]},
                "pending_review",
                "provider_review",
                False,
                False,
            ),
            (
                {"pending_verification_codes": ["individual.verification.document"]},
                "ready",
                "",
                True,
                False,
            ),
            (
                {
                    "payouts_enabled": False,
                    "pending_verification_codes": ["individual.verification.document"],
                },
                "pending_review",
                "provider_review",
                False,
                False,
            ),
            (
                {
                    "pending_verification_codes": ["individual.verification.document"],
                    "requirement_codes": ["individual.id_number"],
                    "requirements_deadline": "past",
                },
                "setup_required",
                "requirements_due",
                False,
                True,
            ),
            (
                {
                    "setup_completed_at": None,
                    "payouts_enabled": False,
                    "requirement_codes": ["individual.id_number"],
                    "requirements_deadline": "future",
                },
                "setup_required",
                "requirements_due",
                False,
                False,
            ),
        ],
        ids=[
            "due_without_deadline",
            "due_before_deadline",
            "due_after_deadline",
            "past_due",
            "payouts_disabled_with_due",
            "payouts_disabled_nothing_due",
            "transfers_inactive_with_due",
            "transfers_inactive_nothing_due",
            "bank_due_without_deadline",
            "bank_due_before_deadline",
            "future_only",
            "future_only_past_future_deadline",
            "terminal_disabled_with_past_due",
            "under_review_with_due",
            "pending_with_payouts_enabled",
            "pending_with_payouts_off",
            "pending_with_due_after_deadline",
            "due_before_setup_completed",
        ],
    )
    def test_requirements_readiness_and_paused_table(
        self,
        db,
        h2,
        traveler,
        overrides,
        expected_status,
        expected_reason,
        expected_ready,
        expected_paused,
    ):
        now = timezone.now()
        resolved = {}
        for key, value in overrides.items():
            if value == "future":
                resolved[key] = now + timedelta(days=5)
            elif value == "past":
                resolved[key] = now - timedelta(minutes=1)
            else:
                resolved[key] = value
        account = make_account(traveler, **resolved)
        verdict = evaluate_readiness(account)
        assert (verdict.status, verdict.reason, verdict.ready) == (
            expected_status,
            expected_reason,
            expected_ready,
        )
        assert payouts_paused_for_requirements(account) is expected_paused
        assert payouts_paused_for_requirements(account, verdict=verdict) is expected_paused

    def test_account_requirements_visibility_depends_on_submission_and_completion(
        self, db, h2, traveler
    ):
        deadline = timezone.now() + timedelta(days=5)

        unsubmitted = make_account(
            traveler,
            provider_account_id="acct_1TESTvis1",
            details_submitted=False,
            setup_completed_at=None,
            payouts_enabled=False,
            requirement_codes=["individual.verification.document"],
            requirements_deadline=deadline,
        )
        assert account_requirements(unsubmitted) == {
            "items": [],
            "deadline": None,
            "payouts_paused": False,
        }
        assert guide_lines(unsubmitted) == []
        assert staff_requirements_summary(unsubmitted) == []
        assert payouts_paused_for_requirements(unsubmitted) is False

        first_submission = make_account(
            traveler,
            provider_account_id="acct_1TESTvis2",
            active=False,
            details_submitted=True,
            setup_completed_at=None,
            payouts_enabled=False,
            requirement_codes=["individual.verification.document"],
            requirements_deadline=deadline,
        )
        StripePayoutAccount.objects.filter(pk=unsubmitted.pk).update(active=False)
        StripePayoutAccount.objects.filter(pk=first_submission.pk).update(active=True)
        first_submission.refresh_from_db()
        assert account_requirements(first_submission) == {
            "items": [{"code": "id_document", "problem": None}],
            "deadline": deadline,
            "payouts_paused": False,
        }
        assert payouts_paused_for_requirements(first_submission) is False

        first_submission.setup_completed_at = timezone.now() - timedelta(days=2)
        first_submission.save(update_fields=["setup_completed_at"])
        assert account_requirements(first_submission) == {
            "items": [{"code": "id_document", "problem": None}],
            "deadline": deadline,
            "payouts_paused": True,
        }
        assert payouts_paused_for_requirements(first_submission) is True

    def test_past_due_requirements_outrank_currently_due(self, db, h2, traveler):
        account = make_account(traveler, past_due_codes=["external_account"])
        assert evaluate_readiness(account).reason == "requirements_past_due"

    def test_a_rejected_account_needs_attention(self, db, h2, traveler):
        account = make_account(traveler, disabled_reason="rejected.fraud")
        verdict = evaluate_readiness(account)
        assert (verdict.status, verdict.reason) == ("needs_attention", "account_disabled")

    def test_an_account_under_review_is_pending_review(self, db, h2, traveler):
        account = make_account(traveler, disabled_reason="under_review")
        assert evaluate_readiness(account).status == "pending_review"

    def test_transfers_inactive_is_not_ready(self, db, h2, traveler):
        account = make_account(traveler, transfers_status="inactive")
        verdict = evaluate_readiness(account)
        assert verdict.ready is False
        assert verdict.reason == "transfers_inactive"

    def test_payouts_disabled_is_not_ready(self, db, h2, traveler):
        account = make_account(traveler, payouts_enabled=False)
        verdict = evaluate_readiness(account)
        assert verdict.ready is False
        assert verdict.reason == "payouts_not_enabled"

    def test_no_eur_bank_is_not_ready(self, db, h2, traveler):
        account = make_account(
            traveler, eur_bank_present=False, external_account_id=""
        )
        verdict = evaluate_readiness(account)
        assert (verdict.status, verdict.reason) == ("setup_required", "eur_bank_required")

    def test_a_non_manual_payout_schedule_is_not_ready(self, db, h2, traveler):
        account = make_account(traveler, payout_schedule_interval="daily")
        verdict = evaluate_readiness(account)
        assert (verdict.status, verdict.reason) == (
            "needs_attention",
            "payout_schedule_unexpected",
        )

    @pytest.mark.parametrize(
        "controller_summary",
        [
            {
                "stripe_dashboard.type": "express",
                "requirement_collection": "stripe",
                "fees.payer": "application",
                "losses.payments": "application",
            },
            {
                "stripe_dashboard.type": "express",
                "requirement_collection": "stripe",
                "fees.payer": "application_express",
                "losses.payments": "application",
            },
        ],
        ids=["old_express_stripe", "legacy_type_express"],
    )
    def test_an_unexpected_controller_needs_attention(
        self, db, h2, traveler, controller_summary
    ):
        account = make_account(traveler, controller_summary=controller_summary)
        verdict = evaluate_readiness(account)
        assert (verdict.status, verdict.reason) == ("needs_attention", "controller_unexpected")

    def test_a_local_compliance_hold_outranks_a_happy_provider(self, db, h2, traveler):
        account = make_account(traveler)
        assert evaluate_readiness(account).ready is True
        FinanceHold.objects.create(
            account=account, kind="compliance", reason_code="review", source_reference="x"
        )
        verdict = evaluate_readiness(account)
        assert (verdict.status, verdict.reason) == ("needs_attention", "compliance_hold")

    def test_a_fully_valid_account_is_ready(self, db, h2, traveler):
        verdict = evaluate_readiness(make_account(traveler))
        assert (verdict.status, verdict.ready) == ("ready", True)

    def test_a_country_that_leaves_the_allowlist_makes_the_account_unavailable(
        self, db, h2, traveler
    ):
        account = make_account(traveler)
        with override_settings(**{**H2, "STRIPE_CONNECT_ALLOWED_COUNTRIES": []}):
            assert evaluate_readiness(account).reason == "country_unsupported"

    def test_a_replaced_account_is_unavailable(self, db, h2, traveler):
        account = make_account(traveler, active=False)
        assert evaluate_readiness(account).reason == "account_replaced"


class TestReadinessRefresh:
    def test_a_refresh_advances_the_generation_and_the_status(self, db, h2, traveler):
        account = make_account(
            traveler,
            status="setup_required",
            transfers_status="pending",
            payouts_enabled=False,
            details_submitted=False,
            eur_bank_present=False,
            external_account_id="",
            readiness_checked_at=timezone.now() - timedelta(minutes=10),
        )
        before = account.readiness_generation
        updated, applied = refresh_account(
            account, gateway=FakeGateway(retrieve=ready_snapshot())
        )
        assert applied is True
        assert updated.readiness_generation == before + 1
        assert updated.status == "ready"

    def test_a_stale_fetch_cannot_regress_a_newer_readiness(self, db, h2, traveler):
        account = make_account(
            traveler, readiness_checked_at=timezone.now() + timedelta(minutes=5)
        )
        # The stored observation is newer than the one this call was issued
        # with, so the older answer must not be written.
        updated, applied = refresh_account(
            account,
            gateway=FakeGateway(
                retrieve=ready_snapshot(
                    payouts_enabled=False, transfers_capability="inactive"
                )
            ),
        )
        assert applied is False
        assert updated.payouts_enabled is True
        assert updated.status == "ready"

    def test_a_deleted_external_account_removes_readiness(self, db, h2, traveler):
        account = make_account(
            traveler, readiness_checked_at=timezone.now() - timedelta(minutes=1)
        )
        updated, _ = refresh_account(
            account,
            gateway=FakeGateway(
                retrieve=ready_snapshot(
                    eur_bank_present=False,
                    eur_bank_account_id="",
                    external_account_count=0,
                )
            ),
        )
        assert updated.status == "setup_required"
        assert updated.status_reason == "eur_bank_required"

    def test_an_answer_for_another_account_is_refused(self, db, h2, traveler):
        account = make_account(
            traveler, readiness_checked_at=timezone.now() - timedelta(minutes=1)
        )
        with pytest.raises(ValidationError):
            refresh_account(
                account,
                gateway=FakeGateway(retrieve=ready_snapshot(account_id="acct_other")),
            )

    def test_a_live_answer_cannot_satisfy_a_test_account(self, db, h2, traveler):
        account = make_account(
            traveler, readiness_checked_at=timezone.now() - timedelta(minutes=1)
        )
        with pytest.raises(ValidationError):
            refresh_account(
                account, gateway=FakeGateway(retrieve=ready_snapshot(livemode=True))
            )

    def test_a_provider_outage_leaves_the_stored_readiness_and_currency_alone(
        self, db, h2, traveler
    ):
        account = make_account(traveler)
        with pytest.raises(ProviderUnavailable):
            refresh_account(
                account, gateway=FakeGateway(retrieve=ProviderUnavailable("down"))
            )
        account.refresh_from_db()
        assert account.status == "ready"
        assert method_of(traveler).currency == "EUR"

    def test_a_refresh_projects_its_verdict_onto_the_method(self, db, h2, traveler):
        account = make_account(
            traveler, readiness_checked_at=timezone.now() - timedelta(minutes=1)
        )
        bind_version(traveler, account)
        refresh_account(
            account,
            gateway=FakeGateway(retrieve=ready_snapshot(transfers_capability="pending")),
        )
        method = method_of(traveler)
        assert method.status == "pending_review"
        assert method.status_reason == "transfers_pending"


# --------------------------------------------------------------------------
# Ownership, mode and creation identity
# --------------------------------------------------------------------------


class TestOwnershipAndMode:
    def test_one_active_account_per_traveler_platform_and_mode(self, db, h2, traveler):
        make_account(traveler)
        with pytest.raises(IntegrityError):
            make_account(
                traveler,
                provider_account_id="acct_second",
                creation_operation_key="fixture-second",
            )

    def test_a_test_account_cannot_serve_a_live_expectation(self, db, h2, traveler):
        account = make_account(traveler)
        with override_settings(**{**H2, "STRIPE_CONNECT_EXPECTED_MODE": "live"}):
            assert evaluate_readiness(account).reason == "mode_mismatch"

    def test_an_account_under_another_platform_is_unavailable(self, db, h2, traveler):
        account = make_account(traveler, platform_id="acct_someone_else")
        assert evaluate_readiness(account).reason == "platform_mismatch"

    def test_creation_asserts_the_platform_before_creating_anything(
        self, db, h2, traveler
    ):
        gateway = FakeGateway(platform="acct_wrong")
        from apps.finance.providers.stripe_connect import ConnectPlatformMismatch

        with pytest.raises(ConnectPlatformMismatch):
            ensure_account(actor=traveler, account_token="ct_1TESTplat", gateway=gateway)
        assert StripePayoutAccount.objects.count() == 0
        assert [name for name, _ in gateway.calls] == ["platform_identity"]

    def test_creation_records_a_local_intent_before_the_provider_call(
        self, db, h2, traveler
    ):
        gateway = FakeGateway()
        ensure_account(actor=traveler, account_token="ct_1TESTintent", gateway=gateway)
        operation = PayoutProviderOperation.objects.get(kind="account_create")
        assert operation.method_id == method_of(traveler).pk
        assert operation.account_scope == PLATFORM
        assert operation.provider_mode == "test"
        assert operation.status == "accepted"
        assert operation.provider_object_id == "acct_1TESTconnected"
        assert operation.account_token == ""
        assert operation.idempotency_key.startswith(f"acct_create:{PLATFORM}:test:")

    def test_a_second_call_reuses_the_account_and_creates_no_second_one(
        self, db, h2, traveler
    ):
        gateway = FakeGateway()
        first = ensure_account(actor=traveler, account_token="ct_1TESTreuse1", gateway=gateway)
        second = ensure_account(actor=traveler, account_token="ct_1TESTreuse2", gateway=gateway)
        assert first.pk == second.pk
        assert [name for name, _ in gateway.calls].count("create_account") == 1

    def test_a_timeout_marks_the_operation_unknown_rather_than_failed(
        self, db, h2, traveler
    ):
        gateway = FakeGateway(create=ProviderUnavailable("timeout"))
        with pytest.raises(ProviderUnavailable):
            ensure_account(actor=traveler, account_token="ct_1TESTtimeout", gateway=gateway)
        operation = PayoutProviderOperation.objects.get(kind="account_create")
        assert operation.status == "unknown"
        assert operation.account_token == "ct_1TESTtimeout"
        assert StripePayoutAccount.objects.count() == 0

    def test_a_cached_rejection_gets_a_new_durable_identity_after_repair(
        self, db, h2, traveler
    ):
        failed_keys = set()

        class CachingGateway(FakeGateway):
            activated = False

            def create_account(self, **kwargs):
                operation = PayoutProviderOperation.objects.get(
                    idempotency_key=kwargs["idempotency_key"]
                )
                assert operation.status == "committed"
                if not self.activated or kwargs["idempotency_key"] in failed_keys:
                    failed_keys.add(kwargs["idempotency_key"])
                    raise ProviderCheckoutRejected("Connect signup required")
                return super().create_account(**kwargs)

        gateway = CachingGateway()
        with pytest.raises(ProviderCheckoutRejected):
            ensure_account(actor=traveler, account_token="ct_1TESTfail", gateway=gateway)
        failed = PayoutProviderOperation.objects.get(kind="account_create")
        gateway.activated = True
        first = ensure_account(actor=traveler, account_token="ct_1TESTgood1", gateway=gateway)
        second = ensure_account(actor=traveler, account_token="ct_1TESTgood2", gateway=gateway)
        failed.refresh_from_db()
        accepted = PayoutProviderOperation.objects.get(status="accepted")
        assert failed.status == "failed" and failed.provider_object_id == "" and failed.account_token == ""
        assert accepted.idempotency_key != failed.idempotency_key
        assert accepted.provider_object_id == first.provider_account_id
        assert accepted.account_token == ""
        assert first.pk == second.pk
        assert StripePayoutAccount.objects.count() == 1
        assert PayoutProviderOperation.objects.count() == 2

    def test_an_unclassified_provider_response_keeps_the_creation_identity(
        self, db, h2, traveler
    ):
        gateway = FakeGateway(create=ProviderError("Malformed success response"))
        with pytest.raises(ProviderError):
            ensure_account(actor=traveler, account_token="ct_1TESTunclass", gateway=gateway)
        operation = PayoutProviderOperation.objects.get(kind="account_create")
        assert operation.status == "unknown"
        recovering = FakeGateway()
        ensure_account(actor=traveler, account_token="ct_1TESTnewer", gateway=recovering)
        replay = [kw for name, kw in recovering.calls if name == "create_account"]
        assert replay[0]["idempotency_key"] == operation.idempotency_key
        assert replay[0]["account_token"] == "ct_1TESTunclass"
        assert PayoutProviderOperation.objects.count() == 1

    def test_an_unknown_creation_replays_the_same_key_inside_the_window(
        self, db, h2, traveler
    ):
        gateway = FakeGateway(create=ProviderUnavailable("timeout"))
        with pytest.raises(ProviderUnavailable):
            ensure_account(actor=traveler, account_token="ct_1TESTorig", gateway=gateway)
        key = PayoutProviderOperation.objects.get(kind="account_create").idempotency_key

        recovering = FakeGateway(create=snapshot())
        account = ensure_account(actor=traveler, account_token="ct_1TESTfresh", gateway=recovering)
        replay = [kw for name, kw in recovering.calls if name == "create_account"]
        assert replay and replay[0]["idempotency_key"] == key
        assert replay[0]["account_token"] == "ct_1TESTorig"
        assert account.provider_account_id == "acct_1TESTconnected"
        assert StripePayoutAccount.objects.count() == 1

    def test_past_the_replay_window_a_complete_listing_without_the_account_starts_afresh(
        self, db, h2, traveler
    ):
        """F1 F-C3, rewritten from "an unresolvable creation blocks": Stripe's
        list calls have no search delay, so a complete listing of the window
        with no match proves the expired creation made no account. It is
        marked failed and the call starts again with a fresh key and token."""
        gateway = FakeGateway(create=ProviderUnavailable("timeout"))
        with pytest.raises(ProviderUnavailable):
            ensure_account(actor=traveler, account_token="ct_1TESTold", gateway=gateway)
        operation = PayoutProviderOperation.objects.get(kind="account_create")
        first = timezone.now() - timedelta(days=2)
        PayoutProviderOperation.objects.filter(pk=operation.pk).update(first_request_at=first)
        recovering = FakeGateway()
        recovering._found = []
        account = ensure_account(actor=traveler, account_token="ct_1TESTnew", gateway=recovering)
        names = [name for name, _ in recovering.calls]
        assert names[:3] == ["platform_identity", "find_account_by_metadata", "platform_identity"]
        searched = dict(recovering.calls)["find_account_by_metadata"]
        assert searched["created_gte"] == int(first.timestamp()) - 60
        assert searched["created_lte"] == int(first.timestamp()) + 25 * 3600
        creates = [kw for name, kw in recovering.calls if name == "create_account"]
        assert len(creates) == 1 and creates[0]["idempotency_key"] != operation.idempotency_key
        assert creates[0]["account_token"] == "ct_1TESTnew"
        operation.refresh_from_db()
        assert operation.status == "failed" and operation.provider_object_id == "" and operation.account_token == ""
        fresh = PayoutProviderOperation.objects.get(status="accepted")
        assert fresh.provider_object_id == account.provider_account_id
        assert method_of(traveler).current_version.stripe_account_id == account.pk

    @pytest.mark.parametrize("found", [None, "two"], ids=["incomplete", "ambiguous"])
    def test_past_the_replay_window_an_unsettled_listing_keeps_the_setup_in_progress(
        self, db, h2, traveler, monkeypatch, caplog, found
    ):
        """F1 F-C3: a listing that is not complete, or that names two accounts,
        settles nothing. The creation stays unknown, nothing is posted, the
        read says the setup is in progress and offers to continue it, and
        retrying account creation on the setup page answers setup_in_progress."""
        with pytest.raises(ProviderUnavailable):
            ensure_account(
                actor=traveler,
                account_token="ct_1TESTstuck",
                gateway=FakeGateway(create=ProviderUnavailable("timeout")),
            )
        operation = PayoutProviderOperation.objects.get(kind="account_create")
        PayoutProviderOperation.objects.filter(pk=operation.pk).update(
            first_request_at=timezone.now() - timedelta(days=2)
        )
        gateway = FakeGateway()
        gateway._found = None if found is None else [
            snapshot(account_id="acct_1TESTa"), snapshot(account_id="acct_1TESTb")]
        with caplog.at_level("WARNING"), pytest.raises(SetupInProgress):
            ensure_account(actor=traveler, account_token="ct_1TESTretry", gateway=gateway)
        event = ("finance.account_creation_listing_incomplete" if found is None
                 else "finance.account_creation_ambiguous")
        assert event in caplog.text
        assert "create_account" not in [name for name, _ in gateway.calls]
        operation.refresh_from_db()
        assert operation.status == "unknown"
        assert PayoutProviderOperation.objects.count() == 1
        client = APIClient()
        client.force_authenticate(traveler)
        eur = client.get(reverse("payout-methods")).json()["eur"]
        assert eur["unavailable_reason"] == SetupInProgress.code
        assert eur["available_actions"] == ["resume_eur_setup"]
        monkeypatch.setattr(accounts, "get_connect_gateway", lambda **kw: gateway)
        linked = client.post(reverse("payout-stripe-onboarding"), {}, format="json")
        assert linked.status_code == 201
        from django.test import Client as DjangoClient
        browser = DjangoClient()
        opened = browser.get(linked.data["onboarding_url"])
        assert opened.status_code == 302
        refused = browser.post(
            reverse("payout-stripe-setup"),
            json.dumps({"action": "create_account", "account_token": "ct_1TESTretry2"}),
            content_type="application/json",
        )
        assert refused.status_code == 409
        assert refused.json() == {"code": "setup_in_progress"}
        assert "create_account" not in [name for name, _ in gateway.calls]
        assert StripePayoutAccount.objects.count() == 0

    def test_an_account_belonging_to_another_traveler_is_never_adopted(
        self, db, h2, traveler
    ):
        other = make_user("h2-other@example.com", is_email_verified=True)
        make_account(other)
        gateway = FakeGateway()
        with pytest.raises(ValidationError):
            ensure_account(actor=traveler, account_token="ct_1TESTadopt", gateway=gateway)

    def test_creation_provisions_the_manual_schedule_when_stripe_defaults_otherwise(
        self, db, h2, traveler
    ):
        gateway = FakeGateway(create=snapshot(payout_schedule_interval="daily"))
        ensure_account(actor=traveler, account_token="ct_1TESTsched", gateway=gateway)
        assert ("set_payout_schedule", ("acct_1TESTconnected", "manual")) in gateway.calls
        # And verified by re-reading, not by assuming the write took.
        assert [name for name, _ in gateway.calls].count("retrieve_account") >= 1

    def test_a_traveler_cannot_reach_another_travelers_account_through_the_api(
        self, db, h2, traveler
    ):
        account = make_account(traveler)
        bind_version(traveler, account)
        intruder = make_user("h2-intruder@example.com", is_email_verified=True)
        set_preference(
            actor=intruder,
            currency="EUR",
            enabled=True,
            country="FR",
            expected_revision=0,
        )
        client = APIClient()
        client.force_authenticate(intruder)
        response = client.post(reverse("payout-stripe-refresh"), {}, format="json")
        assert response.status_code == 400
        assert response.json()["code"] == "payout_setup_invalid"

    def test_no_request_field_can_name_a_connected_account(self, db, h2, traveler):
        client = APIClient()
        client.force_authenticate(traveler)
        response = client.post(
            reverse("payout-stripe-onboarding"),
            {"country": "FR", "account": "acct_attacker_supplied"},
            format="json",
        )
        assert response.status_code == 400
        assert StripePayoutAccount.objects.count() == 0


# --------------------------------------------------------------------------
# Onboarding security
# --------------------------------------------------------------------------


class TestOnboardingSecurity:
    def test_onboarding_is_refused_without_authentication(self, db, h2):
        response = APIClient().post(reverse("payout-stripe-onboarding"), {}, format="json")
        assert response.status_code in (401, 403)

    def test_the_dashboard_route_is_gone(self, db, h2, traveler):
        assert APIClient().post("/api/payouts/methods/stripe/dashboard", {}, format="json").status_code == 404
        client = APIClient()
        client.force_authenticate(traveler)
        assert client.post("/api/payouts/methods/stripe/dashboard", {}, format="json").status_code == 404

    def test_a_link_is_returned_to_the_owner_and_never_persisted(
        self, db, h2, traveler, caplog
    ):
        gateway = FakeGateway()
        with caplog.at_level("INFO"):
            result = start_onboarding(actor=traveler, gateway=gateway)
        parsed = urlparse(result["url"])
        assert f"{parsed.scheme}://{parsed.netloc}{parsed.path}" == (
            "https://api.shiptrip.test" + reverse("payout-stripe-setup")
        )
        state = parse_qs(parsed.query)["state"][0]
        assert read_onboarding_state(state, purpose=STATE_OPEN)["u"] == traveler.pk
        assert state not in caplog.text
        assert result["url"] not in caplog.text
        from apps.admin_panel.models import AdminAuditLog

        rendered = json.dumps(
            list(AdminAuditLog.objects.values("action", "after")), default=str
        )
        assert state not in rendered
        assert "/payouts/stripe/setup" not in rendered

    def test_the_signed_state_binds_user_method_account_and_mode(
        self, db, h2, traveler
    ):
        account = make_account(traveler)
        method = bind_version(traveler, account)
        payload = read_onboarding_state(
            sign_onboarding_state(
                user=traveler, method=method, account=account, purpose=STATE_PAGE
            ),
            purpose=STATE_PAGE,
        )
        assert payload["u"] == traveler.pk
        assert payload["v"] == str(method.current_version.public_reference)
        assert payload["a"] == str(account.public_reference)
        assert payload["d"] == "test"
        assert payload["cc"] == ""

    def test_an_expired_state_is_refused(self, db, h2, traveler):
        account = make_account(traveler)
        method = bind_version(traveler, account)
        state = sign_onboarding_state(
            user=traveler, method=method, account=account, purpose=STATE_PAGE
        )
        with override_settings(**{**H2, "STRIPE_CONNECT_STATE_TTL_SECONDS": 0}):
            time.sleep(1.1)
            with pytest.raises(ValidationError):
                read_onboarding_state(state, purpose=STATE_PAGE)

    def test_an_authentic_but_malformed_state_is_refused_not_crashed(
        self, db, h2, traveler
    ):
        """Signed is not the same as well-formed.

        The fields go straight into a typed query, so a state carrying the
        right signature and the wrong types must be a refusal rather than a
        500 on an unauthenticated page.
        """

        signer = TimestampSigner(salt=STATE_PAGE)
        for broken in (
            {"u": "not-an-int", "m": "m", "v": "v", "a": "a", "p": PLATFORM, "d": "test", "n": "n", "cc": ""},
            {"u": traveler.pk, "m": "", "v": "v", "a": "a", "p": PLATFORM, "d": "test", "n": "n", "cc": ""},
            {"u": traveler.pk, "m": "m", "v": "v", "a": 7, "p": PLATFORM, "d": "test", "n": "n", "cc": ""},
            {"u": traveler.pk, "m": "m", "v": "", "a": "a", "p": PLATFORM, "d": "test", "n": "n", "cc": ""},
            {"u": traveler.pk, "m": "m", "v": "v", "a": "a", "p": PLATFORM, "d": "test", "n": "n", "cc": 9},
        ):
            with pytest.raises(ValidationError):
                read_onboarding_state(
                    signer.sign(json.dumps(broken)), purpose=STATE_PAGE
                )

    def test_a_state_naming_an_account_reference_that_is_not_a_uuid_is_refused(
        self, db, h2, traveler
    ):
        with pytest.raises(ValidationError):
            resolve_state(
                {
                    "u": traveler.pk,
                    "m": "m",
                    "v": "v",
                    "a": "not-a-uuid",
                    "p": PLATFORM,
                    "d": "test",
                    "n": "n",
                    "cc": "",
                }
            )

    def test_a_forged_state_is_refused(self, db, h2, traveler):
        forged = TimestampSigner(salt="not-the-right-salt").sign(
            json.dumps({"u": traveler.pk, "m": "x", "a": "y", "p": PLATFORM, "d": "test", "n": "n"})
        )
        for purpose in (STATE_OPEN, STATE_PAGE):
            with pytest.raises(ValidationError):
                read_onboarding_state(forged, purpose=purpose)

    def test_a_state_naming_another_users_account_resolves_to_nothing(
        self, db, h2, traveler
    ):
        account = make_account(traveler)
        method = bind_version(traveler, account)
        payload = read_onboarding_state(
            sign_onboarding_state(
                user=traveler, method=method, account=account, purpose=STATE_PAGE
            ),
            purpose=STATE_PAGE,
        )
        payload["u"] = make_user("h2-elsewhere@example.com").pk
        with pytest.raises(ValidationError):
            resolve_state(payload)

    def test_a_state_naming_another_account_resolves_to_nothing(self, db, h2, traveler):
        account = make_account(traveler)
        method = bind_version(traveler, account)
        payload = read_onboarding_state(
            sign_onboarding_state(
                user=traveler, method=method, account=account, purpose=STATE_PAGE
            ),
            purpose=STATE_PAGE,
        )
        payload["a"] = "00000000-0000-0000-0000-000000000000"
        with pytest.raises(ValidationError):
            resolve_state(payload)

    def test_a_state_minted_in_another_mode_is_refused(self, db, h2, traveler):
        account = make_account(traveler)
        method = bind_version(traveler, account)
        payload = read_onboarding_state(
            sign_onboarding_state(
                user=traveler, method=method, account=account, purpose=STATE_PAGE
            ),
            purpose=STATE_PAGE,
        )
        with override_settings(**{**H2, "STRIPE_CONNECT_EXPECTED_MODE": "live"}):
            with pytest.raises(ValidationError):
                resolve_state(payload)

    def test_the_setup_link_uses_the_configured_public_base_url_and_requires_it(
        self, db, h2, traveler
    ):
        gateway = FakeGateway()
        with override_settings(**{**H2, "PAYMENTS_PUBLIC_BASE_URL": ""}):
            with pytest.raises(ConnectUnavailable):
                start_onboarding(actor=traveler, gateway=gateway)
        assert gateway.calls == []
        assert StripePayoutAccount.objects.count() == 0

        traveler.preferred_language = "fr"
        traveler.save(update_fields=["preferred_language"])
        result = start_onboarding(actor=traveler, gateway=gateway)
        assert result["url"].startswith(
            "https://api.shiptrip.test/payouts/stripe/setup?state="
        )
        assert result["url"].endswith("&lang=fr")

    def test_opening_the_setup_page_does_not_mark_the_account_ready(
        self, db, h2, traveler, client, monkeypatch
    ):
        account = make_account(
            traveler,
            status="setup_required",
            transfers_status="pending",
            payouts_enabled=False,
            details_submitted=False,
            eur_bank_present=False,
            external_account_id="",
            readiness_checked_at=timezone.now() - timedelta(minutes=5),
        )
        method = bind_version(traveler, account)
        state = sign_onboarding_state(
            user=traveler, method=method, account=account, purpose=STATE_OPEN
        )
        # Stripe still reports an unfinished account; opening the page claims nothing.
        with_fake = FakeGateway(retrieve=snapshot())
        monkeypatch.setattr(accounts, "get_connect_gateway", lambda **kw: with_fake)
        response = client.get(
            reverse("payout-stripe-setup"), {"state": state}, follow=True
        )
        assert response.status_code == 200
        account.refresh_from_db()
        assert account.status != "ready"

    def test_an_invalid_setup_state_renders_a_neutral_expired_page(self, db, h2, client):
        response = client.get(reverse("payout-stripe-setup"), {"state": "nonsense"})
        assert response.status_code == 400
        assert b"expired" in response.content.lower()

    def test_resume_setup_mints_a_new_short_lived_link_when_authenticated(
        self, db, h2, traveler, monkeypatch
    ):
        gateway = FakeGateway()
        now = time.time()
        monkeypatch.setattr("django.core.signing.time.time", lambda: now)
        first = start_onboarding(actor=traveler, gateway=gateway)
        later = now + 2
        monkeypatch.setattr("django.core.signing.time.time", lambda: later)
        second = start_onboarding(actor=traveler, gateway=gateway)
        assert first["url"] != second["url"]
        assert isinstance(second["expires_at"], int)
        assert second["expires_at"] == int(later) + state_ttl(STATE_OPEN)
        # Issuing the setup link never creates a Stripe account before agreement acceptance.
        assert gateway.calls == []
        assert StripePayoutAccount.objects.count() == 0


class TestSetupForm:
    @pytest.fixture
    def account(self, traveler):
        return make_account(
            traveler,
            status="setup_required",
            transfers_status="pending",
            payouts_enabled=False,
            details_submitted=False,
            eur_bank_present=False,
            external_account_id="",
        )

    @pytest.fixture
    def page_state(self, traveler, account):
        method = bind_version(traveler, account)
        return read_onboarding_state(
            sign_onboarding_state(
                user=traveler, method=method, account=account, purpose=STATE_PAGE
            ),
            purpose=STATE_PAGE,
        )

    @pytest.mark.parametrize("signed", [STATE_OPEN, STATE_PAGE])
    @pytest.mark.parametrize("read", [STATE_OPEN, STATE_PAGE])
    def test_a_state_serves_only_the_purpose_it_was_signed_for(
        self, traveler, account, signed, read
    ):
        method = bind_version(traveler, account)
        state = sign_onboarding_state(
            user=traveler, method=method, account=account, purpose=signed
        )
        if signed == read:
            assert read_onboarding_state(state, purpose=read)["u"] == traveler.pk
        else:
            with pytest.raises(ValidationError):
                read_onboarding_state(state, purpose=read)

    def test_the_address_the_app_opens_lives_five_minutes(self, traveler, account, monkeypatch):
        method = bind_version(traveler, account)
        opened, page = (
            sign_onboarding_state(
                user=traveler, method=method, account=account, purpose=purpose
            )
            for purpose in (STATE_OPEN, STATE_PAGE)
        )
        later = time.time() + 5 * 60 + 2
        monkeypatch.setattr("django.core.signing.time.time", lambda: later)
        with pytest.raises(ValidationError):
            read_onboarding_state(opened, purpose=STATE_OPEN)
        assert read_onboarding_state(page, purpose=STATE_PAGE)

    def test_each_secret_is_for_the_travelers_own_account_and_audited_without_it(
        self, traveler, account, page_state, caplog
    ):
        from apps.admin_panel.models import AdminAuditLog

        gateway = FakeGateway()
        with caplog.at_level("INFO"):
            for _ in range(2):
                secret, _ = setup_form_session(page_state, gateway=gateway)
                assert secret == "accs_secret_x"
        assert gateway.calls == [
            (
                "create_setup_form_session",
                {
                    "account_id": account.provider_account_id,
                    "component": "account_onboarding",
                    "collect_external_account": True,
                },
            )
        ] * 2
        rows = AdminAuditLog.objects.filter(action="payout_account.setup_form_opened")
        assert [row.actor_id for row in rows] == [traveler.pk] * 2
        assert "accs_secret_x" not in json.dumps(list(rows.values()), default=str)
        assert "accs_secret_x" not in caplog.text

    def test_a_ready_account_requires_email_confirmation_before_opening_management(
        self, traveler
    ):
        ready = make_account(traveler)
        method = bind_version(traveler, ready)
        state = read_onboarding_state(
            sign_onboarding_state(
                user=traveler, method=method, account=ready, purpose=STATE_PAGE
            ),
            purpose=STATE_PAGE,
        )
        gateway = FakeGateway()
        with pytest.raises(ChangeConfirmationRequired):
            setup_form_session(state, gateway=gateway)
        assert gateway.calls == []

    @pytest.mark.parametrize(
        "change", [{"is_banned": True}, {"is_active": False}, {"is_email_verified": False}]
    )
    def test_a_traveler_who_lost_access_never_reaches_stripe(
        self, traveler, page_state, change
    ):
        type(traveler).objects.filter(pk=traveler.pk).update(**change)
        gateway = FakeGateway()
        with pytest.raises(ValidationError):
            setup_form_session(page_state, gateway=gateway)
        assert gateway.calls == []

    @pytest.mark.parametrize("change", ["turned_off", "country_closed"])
    def test_a_setup_that_no_longer_counts_never_reaches_stripe(
        self, traveler, page_state, change
    ):
        settings = {}
        if change == "turned_off":
            TravelerPayoutMethod.objects.filter(traveler=traveler).update(enabled=False)
        else:
            settings = {"STRIPE_CONNECT_ALLOWED_COUNTRIES": ["DE"]}
        gateway = FakeGateway()
        with override_settings(**{**H2, **settings}), pytest.raises(ValidationError):
            setup_form_session(page_state, gateway=gateway)
        assert gateway.calls == []

    def test_two_links_made_in_the_same_second_are_two_links(
        self, traveler, account, monkeypatch
    ):
        method = bind_version(traveler, account)
        now = time.time()
        monkeypatch.setattr("django.core.signing.time.time", lambda: now)
        links = {
            sign_onboarding_state(
                user=traveler, method=method, account=account, purpose=STATE_OPEN
            )
            for _ in range(2)
        }
        assert len(links) == 2

    def test_a_replaced_account_never_reaches_stripe(self, traveler, account, page_state):
        StripePayoutAccount.objects.filter(pk=account.pk).update(active=False)
        newer = make_account(traveler, provider_account_id="acct_1TESTnewer")
        bind_version(traveler, newer)
        gateway = FakeGateway()
        with pytest.raises(ValidationError):
            setup_form_session(page_state, gateway=gateway)
        assert gateway.calls == []

    @pytest.mark.parametrize("change", ["ban", "turn_off", "new_declaration", "retire"])
    def test_a_change_while_stripe_answers_keeps_the_secret_back(
        self, traveler, account, page_state, change
    ):
        from apps.admin_panel.models import AdminAuditLog

        class Slow(FakeGateway):
            def create_setup_form_session(
                self, *, account_id, component="account_onboarding", collect_external_account=True
            ):
                if change == "ban":
                    type(traveler).objects.filter(pk=traveler.pk).update(is_banned=True)
                elif change == "turn_off":
                    TravelerPayoutMethod.objects.filter(traveler=traveler).update(enabled=False)
                elif change == "retire":
                    StripePayoutAccount.objects.filter(pk=account.pk).update(active=False)
                else:
                    bind_version(traveler, account)
                return super().create_setup_form_session(
                    account_id=account_id,
                    component=component,
                    collect_external_account=collect_external_account,
                )

        with pytest.raises(Exception) as refused:
            setup_form_session(page_state, gateway=Slow())
        assert refused.type.__name__ in ("TravelerRequired", "PreferenceChanged")
        assert not AdminAuditLog.objects.filter(
            action="payout_account.setup_form_opened"
        ).exists()

    def test_the_switch_is_read_when_the_form_asks(self, page_state):
        gateway = FakeGateway()
        with override_settings(**{**H2, "STRIPE_CONNECT_ENABLED": False}):
            with pytest.raises(ConnectUnavailable):
                setup_form_session(page_state, gateway=gateway)
        assert gateway.calls == []

    def test_a_provider_failure_is_reported_as_one(self, page_state):
        class Down(FakeGateway):
            def create_setup_form_session(
                self, *, account_id, component="account_onboarding", collect_external_account=True
            ):
                raise ProviderUnavailable("down")

        with pytest.raises(ProviderUnavailable):
            setup_form_session(page_state, gateway=Down())


class TestExpressDashboardRemoved:
    def test_open_dashboard_and_express_dashboard_route_no_longer_exist(
        self, db, h2, traveler
    ):
        assert not hasattr(accounts, "open_dashboard")
        account = make_account(traveler)
        bind_version(traveler, account)
        client = APIClient()
        client.force_authenticate(traveler)
        response = client.post("/api/payouts/methods/stripe/dashboard", {}, format="json")
        assert response.status_code == 404


# --------------------------------------------------------------------------
# Admin visibility
# --------------------------------------------------------------------------


class TestAdminVisibility:
    """The minimum useful Finance view, and nothing more than that."""

    STATIC = override_settings(
        STORAGES={
            "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
            "staticfiles": {
                "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
            },
        }
    )

    def _console(self, django_client, role):
        from apps.accounts.models import User
        from apps.admin_panel.permissions import assign_admin_roles

        staff = User.objects.create_user(
            username=f"h2-{role}@example.com",
            email=f"h2-{role}@example.com",
            password="Sup3rStrongPass!",
            full_name=role,
            is_staff=True,
        )
        assign_admin_roles(staff, [role])
        staff_login(django_client, staff)
        with self.STATIC:
            return django_client.get("/admin/finance/payout-accounts/")

    def test_finance_can_see_setup_state(self, db, h2, traveler, client):
        make_account(traveler, transfers_status="active")
        response = self._console(client, "finance")
        assert response.status_code == 200
        page = response.content.decode()
        assert "<h1>Payout methods</h1>" in page and "Whether Stripe can pay each traveler." in page
        assert "Ready" in page

    def test_support_cannot_see_payout_accounts(self, db, h2, traveler, client):
        make_account(traveler)
        assert self._console(client, "support").status_code == 403

    def test_ops_cannot_see_payout_accounts(self, db, h2, traveler, client):
        make_account(traveler)
        assert self._console(client, "ops").status_code == 403

    def test_the_page_masks_the_account_and_carries_no_bank_data(
        self, db, h2, traveler, client
    ):
        make_account(traveler)
        page = self._console(client, "finance").content.decode()
        assert "acct_1TESTconnected" not in page
        assert "acct_1TE" in page
        assert "ba_1TESTbank" not in page

    def test_the_page_reads_the_same_readiness_authority(self, db, h2, traveler, client):
        account = make_account(traveler, disabled_reason="rejected.fraud")
        page = self._console(client, "finance").content.decode()
        assert evaluate_readiness(account).reason.replace("_", " ") in page


# --------------------------------------------------------------------------
# Mobile contract
# --------------------------------------------------------------------------


class TestMobileContract:
    def test_the_projection_carries_states_and_codes_but_no_provider_payload(
        self, db, h2, traveler
    ):
        account = make_account(
            traveler,
            requirement_codes=["individual.id_number"],
            requirements_deadline=timezone.now() - timedelta(hours=1),
        )
        method = bind_version(traveler, account)
        projection = stripe_setup_projection(method)
        assert projection["status"] == "setup_required"
        assert projection["status_reason"] == "requirements_due"
        assert projection["supported_countries"] == ["FR"]
        assert projection["account_reference"] is None
        assert "acct_1TESTconnected" not in json.dumps(projection, default=str)
        assert "individual.id_number" not in json.dumps(projection, default=str)
        assert projection["payouts_execution_enabled"] is False

    def test_the_methods_read_offers_the_actions_the_screen_needs(
        self, db, h2, traveler
    ):
        # F1: the next actions have one authority, the H6A read model, which
        # follows the gates that refuse the write. The H2 readiness projection
        # no longer carries its own `can_start_onboarding`/`can_manage` flags.
        from apps.finance.payout_mobile import eur_method, setup_gate

        method = method_of(traveler)
        assert "can_start_onboarding" not in stripe_setup_projection(method)
        assert eur_method(method, setup_gate(traveler))["available_actions"] == [
            "configure_eur"
        ]
        account = make_account(traveler)
        method = bind_version(traveler, account)
        actions = eur_method(method, setup_gate(traveler))["available_actions"]
        assert "manage_eur" in actions and "configure_eur" not in actions

    def test_the_methods_list_exposes_the_same_single_authority(
        self, db, h2, traveler
    ):
        account = make_account(traveler, transfers_status="pending")
        bind_version(traveler, account)
        client = APIClient()
        client.force_authenticate(traveler)
        body = client.get(reverse("payout-methods")).json()
        setup = body["methods"][0]["stripe_setup"]
        assert setup["status"] == evaluate_readiness(account).status

    def test_with_connect_disabled_the_read_reports_unavailable_setup(
        self, db, h2, traveler
    ):
        from apps.finance.payout_mobile import eur_method, setup_gate

        with override_settings(**{**H2, "STRIPE_CONNECT_ENABLED": False}):
            projection = eur_method(method_of(traveler), setup_gate(traveler))
        assert projection["supported"] is False
        assert projection["available_actions"] == []
        assert projection["unavailable_reason"] == "stripe_connect_unavailable"
