"""Manual EUR payouts: validation, profile review, funding, execution and DB guards."""

from __future__ import annotations

import json
from copy import deepcopy
from datetime import timedelta
from unittest.mock import patch

import pytest
from django.core.exceptions import ValidationError
from django.db import DatabaseError, transaction
from django.db.models import Sum
from django.test import override_settings
from django.utils import timezone

from apps.admin_panel.permissions import assign_admin_roles
from apps.core.business_settings import (
    activate_business_settings,
    get_active_business_settings,
)
from apps.core.models import BusinessSettingsVersion
from apps.deals.models import Deal
from apps.finance.models import (
    DzdPayoutProfileRevision,
    LedgerEntry,
    PaymentAttempt,
    Payout,
    PayoutAttempt,
    PayoutMethodVersion,
    ScheduledJob,
    TravelerPayoutMethod,
)
from apps.finance.payout_evidence import upload_evidence
from apps.finance.payout_manual import begin, confirm, prepare
from apps.finance.payout_manual_eur import (
    MANUAL_EUR_COUNTRIES,
    ManualEurPayoutsDisabled,
    manual_eur_enabled,
    validate_manual_eur_bank,
)
from apps.finance.payout_manual_profiles import (
    approved_profile,
    reveal_profile,
    review_profile,
)
from apps.finance.payout_profiles import (
    assign_identity_review,
    attest_identity,
    set_preference,
    submit_eur_manual_profile,
)
from apps.finance.payout_release import evaluate_payout_release
from apps.finance.payout_snapshots import order_methods, preflight
from apps.finance.services import FundingRefused
from apps.finance.tests.factories import (
    approve_kyc,
    build_scenario,
    make_user,
    pending_test_capture,
    reconcile_test_capture,
)
from apps.finance.tests.test_phase8fh4_manual import (  # noqa: F401
    configured_h4,  # noqa: F811
    image_upload,
)

pytestmark = pytest.mark.django_db


def _iban_rest(country: str, digits: str) -> str:
    lengths = {"AE": 19, "TR": 22, "QA": 25, "SA": 20, "TN": 20}
    return (digits * 4)[: lengths[country]]


def make_iban(country: str, rest: str | None = None) -> str:
    rest = rest or _iban_rest(country, "123456789")
    body = f"{country}00{rest}"
    rearranged = body[4:] + body[:4]
    digits = "".join(
        str(ord(c) - ord("A") + 10) if c.isalpha() else c for c in rearranged
    )
    check = 98 - int(digits) % 97
    return f"{country}{check:02d}{rest}"


def make_bic(country: str) -> str:
    return f"TEST{country}AD"


def set_manual_eur_switch(enabled: bool) -> BusinessSettingsVersion:
    active = get_active_business_settings()
    policy = deepcopy(active.policy)
    policy["payments"]["payout"]["manual_eur_enabled"] = enabled
    version = BusinessSettingsVersion.objects.create(
        version=active.version + 1,
        policy=policy,
        status=BusinessSettingsVersion.Status.DRAFT,
        commission_rate_bps=active.commission_rate_bps,
        pricing_version=active.pricing_version,
    )
    return activate_business_settings(version)


def make_traveler(prefix: str):
    user = make_user(f"{prefix}@example.com", is_email_verified=True)
    user.role = "traveler"
    user.save(update_fields=["role"])
    approve_kyc(user, prefix)
    return user


def setup_manual_eur(
    prefix: str,
    *,
    country: str = "AE",
    iban: str | None = None,
    bic: str | None = None,
    approve: bool = True,
    proof=None,
):
    traveler = make_traveler(f"{prefix}-traveler")
    admin = make_user(f"{prefix}-admin@example.com", is_staff=True)
    reviewer = make_user(f"{prefix}-reviewer@example.com", is_staff=True)
    assign_admin_roles(admin, ["finance"])
    assign_admin_roles(reviewer, ["trust_verification"])
    return _setup_manual_eur_on(
        traveler,
        admin,
        reviewer,
        country=country,
        iban=iban,
        bic=bic,
        approve=approve,
        proof=proof,
    )


def _setup_manual_eur_on(
    traveler,
    admin,
    reviewer,
    *,
    country="AE",
    iban=None,
    bic=None,
    approve=True,
    proof=None,
):
    method = set_preference(
        actor=traveler,
        currency="EUR",
        enabled=True,
        country=country,
        expected_revision=0,
    )
    proof = proof or upload_evidence(actor=traveler, upload=image_upload())
    account = iban or make_iban(country)
    method = submit_eur_manual_profile(
        actor=traveler,
        expected_revision=method.revision,
        first_name="QA",
        last_name="Synthetic",
        bank_country=country,
        iban=account,
        bic=bic or make_bic(country),
        bank_name="Synthetic Bank",
        proof_reference=proof.public_reference,
    )
    profile = method.current_version.dzd_profile_revision
    assignment = assign_identity_review(
        actor=admin, traveler_id=traveler.pk, reviewer_id=reviewer.pk
    )
    attest_identity(
        actor=reviewer,
        assignment_reference=assignment.public_reference,
        given_name="QA",
        family_name="Synthetic",
    )
    if approve:
        review_profile(actor=admin, reference=profile.public_reference, approve=True)
        method.refresh_from_db()
    return traveler, method, profile, admin, reviewer, proof


def make_manual_eur_scenario(prefix: str, *, approve: bool = True):
    with override_settings(PAYOUT_PROFILES_ENABLED=False):
        scenario = build_scenario(prefix=prefix)
        scenario.accept(reward_eur_cents=6000)
    scenario.traveler.role = "traveler"
    scenario.traveler.save(update_fields=["role"])
    assign_admin_roles(scenario.admin, ["finance"])
    assign_admin_roles(scenario.outsider, ["trust_verification"])
    traveler, method, profile, admin, reviewer, proof = _setup_manual_eur_on(
        scenario.traveler,
        scenario.admin,
        scenario.outsider,
        approve=approve,
    )
    return scenario, method, profile, admin, reviewer, proof


def build_funded_manual_eur(prefix: str, *, approve: bool = True):
    scenario, method, profile, admin, reviewer, proof = make_manual_eur_scenario(
        prefix, approve=approve
    )
    capture = pending_test_capture(scenario.balance_order(), provider="stripe")
    assert reconcile_test_capture(capture) == "applied"
    payout = Payout.objects.get(deal=scenario.deal)
    assert payout.traveler_id == scenario.traveler.pk
    return scenario, payout, method, profile, admin, capture


def deliver_and_release(scenario, payout):
    now = timezone.now()
    Deal.objects.filter(pk=scenario.deal.pk).update(
        status="protection_window",
        pickup_confirmed_at=now - timedelta(hours=96),
        delivery_code_available_at=now - timedelta(hours=95),
        delivery_code_released_at=now - timedelta(hours=95),
        delivery_confirmed_at=now - timedelta(hours=72),
        funded_scheduled_arrival_floor_at=now - timedelta(hours=73),
        protection_ends_at=now - timedelta(hours=24),
    )
    evaluate_payout_release(deal_id=scenario.deal.pk)
    payout.refresh_from_db()
    return payout


# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------


def test_manual_eur_bank_validation_table():
    for country in ("AE", "TR", "QA", "SA", "TN"):
        details = validate_manual_eur_bank(
            bank_country=country.lower(),
            iban=f"  {make_iban(country)}  ",
            bic=f" {make_bic(country).lower()} ",
        )
        assert details["bank_country"] == country
        assert details["iban"] == make_iban(country)
        assert details["bic"] == make_bic(country)
        assert details["iban_last_four"] == make_iban(country)[-4:]

    # Bad checksum.
    bad = make_iban("AE")
    bad = bad[:2] + f"{(int(bad[2:4]) + 1) % 100:02d}" + bad[4:]
    with pytest.raises(ValidationError) as exc:
        validate_manual_eur_bank(
            bank_country="AE", iban=bad, bic=make_bic("AE")
        )
    assert "iban" in exc.value.message_dict

    # IBAN of another country.
    with pytest.raises(ValidationError) as exc:
        validate_manual_eur_bank(
            bank_country="AE", iban=make_iban("SA"), bic=make_bic("AE")
        )
    assert "iban" in exc.value.message_dict

    # CN and MA use a plain account number.
    for country in ("CN", "MA"):
        details = validate_manual_eur_bank(
            bank_country=country,
            iban="bd0012 3456789",
            bic=make_bic(country),
        )
        assert details["iban"] == "BD00123456789"
        assert details["iban_last_four"] == "6789"
    with pytest.raises(ValidationError):
        validate_manual_eur_bank(
            bank_country="CN", iban="12345", bic=make_bic("CN")
        )

    # BIC length and country.
    for bad_bic in ("TESTAE", "TESTAEADX", "TESTAEADX123"):
        with pytest.raises(ValidationError) as exc:
            validate_manual_eur_bank(
                bank_country="AE", iban=make_iban("AE"), bic=bad_bic
            )
        assert "bic" in exc.value.message_dict
    with pytest.raises(ValidationError) as exc:
        validate_manual_eur_bank(
            bank_country="AE", iban=make_iban("AE"), bic="TESTTRAD"
        )
    assert "bic" in exc.value.message_dict

    # Stripe countries and Algeria are refused.
    for country in ("FR", "DE", "ES", "DZ", "US"):
        with pytest.raises(ValidationError) as exc:
            validate_manual_eur_bank(
                bank_country=country, iban="12345678", bic=make_bic("AE")
            )
        assert "bank_country" in exc.value.message_dict


# ---------------------------------------------------------------------------
# Preference
# ---------------------------------------------------------------------------


def test_set_preference_switches_between_manual_and_stripe(configured_h4):  # noqa: F811
    traveler = make_traveler("eur-pref")
    method = set_preference(
        actor=traveler,
        currency="EUR",
        enabled=True,
        country="AE",
        expected_revision=0,
    )
    assert method.method == "manual"
    version = method.current_version
    assert version.rail == "manual"
    assert version.currency == "EUR"
    assert version.country == "AE"
    assert version.dzd_profile_revision_id is None
    assert method.status == "setup_required"

    method = set_preference(
        actor=traveler,
        currency="EUR",
        enabled=True,
        country="FR",
        expected_revision=method.revision,
    )
    assert method.method == "stripe_connect"
    version = method.current_version
    assert version.rail == "stripe_transfer"
    assert version.currency == "EUR"
    assert version.country == "FR"
    assert method.status == "setup_required"
    assert TravelerPayoutMethod.objects.filter(traveler=traveler, currency="EUR").count() == 1


def test_manual_eur_switch_reads_on_when_the_policy_never_set_it(configured_h4):  # noqa: F811
    active = get_active_business_settings()
    assert "manual_eur_enabled" not in active.policy["payments"]["payout"]
    assert manual_eur_enabled() is True
    set_manual_eur_switch(False)
    assert manual_eur_enabled() is False


def test_set_preference_unknown_country_and_disabled_switch(configured_h4):  # noqa: F811
    traveler = make_traveler("eur-pref-refuse")
    with pytest.raises(ValidationError) as exc:
        set_preference(
            actor=traveler,
            currency="EUR",
            enabled=True,
            country="US",
            expected_revision=0,
        )
    assert type(exc.value).code == "payout_country_unsupported"
    assert not TravelerPayoutMethod.objects.filter(traveler=traveler).exists()

    traveler = make_traveler("eur-pref-off")
    set_manual_eur_switch(False)
    with pytest.raises(ManualEurPayoutsDisabled) as exc:
        set_preference(
            actor=traveler,
            currency="EUR",
            enabled=True,
            country="AE",
            expected_revision=0,
        )
    assert type(exc.value).code == "manual_eur_payouts_disabled"
    assert not TravelerPayoutMethod.objects.filter(traveler=traveler).exists()


# ---------------------------------------------------------------------------
# Profile submission and review
# ---------------------------------------------------------------------------


def test_submit_eur_profile_success_audit_and_pending_review(configured_h4):  # noqa: F811
    from apps.admin_panel.models import AdminAuditLog

    traveler, method, profile, _admin, _reviewer, proof = setup_manual_eur(
        "eur-submit", approve=False
    )
    assert profile.currency == "EUR"
    assert profile.bank_country == "AE"
    assert profile.iban_last_four == make_iban("AE")[-4:]
    assert profile.iban_encrypted and make_iban("AE") not in profile.iban_encrypted
    assert profile.bic_encrypted and make_bic("AE") not in profile.bic_encrypted
    assert profile.bank_name_encrypted and "Synthetic Bank" not in profile.bank_name_encrypted
    assert profile.ccp_number_encrypted == ""
    assert profile.evidence_id == proof.pk
    assert method.current_version.dzd_profile_revision_id == profile.pk
    assert method.current_version.rail == "manual"
    assert method.current_version.currency == "EUR"
    assert method.status == "pending_review"
    assert method.status_reason == "profile_review_required"
    actions = set(AdminAuditLog.objects.values_list("action", flat=True))
    assert {
        "payout_profile.proof_attached",
        "payout_profile.submitted",
        "payout_method.destination_versioned",
    } <= actions


def test_submit_eur_profile_duplicate_account_across_users(configured_h4):  # noqa: F811
    traveler, method, profile, *_ = setup_manual_eur(
        "eur-dup-1", approve=False
    )
    assert method.status_reason == "profile_review_required"
    iban = make_iban("AE")
    proof = upload_evidence(actor=make_traveler("eur-dup-other"), upload=image_upload())
    other = proof.owner
    other_method = set_preference(
        actor=other,
        currency="EUR",
        enabled=True,
        country="AE",
        expected_revision=0,
    )
    other_method = submit_eur_manual_profile(
        actor=other,
        expected_revision=other_method.revision,
        first_name="QA",
        last_name="Synthetic",
        bank_country="AE",
        iban=iban,
        bic=make_bic("AE"),
        bank_name="Synthetic Bank",
        proof_reference=proof.public_reference,
    )
    assert other_method.status_reason == "cross_user_account_review"


def test_submit_eur_profile_refuses_reused_proof_switch_off_and_wrong_country(
    configured_h4,  # noqa: F811
):
    traveler, method, profile, *_ = setup_manual_eur(
        "eur-proof", approve=False
    )
    proof = profile.evidence
    with pytest.raises(ValidationError):
        submit_eur_manual_profile(
            actor=traveler,
            expected_revision=method.revision,
            first_name="QA",
            last_name="Synthetic",
            bank_country="AE",
            iban=make_iban("AE"),
            bic=make_bic("AE"),
            bank_name="Synthetic Bank",
            proof_reference=proof.public_reference,
        )

    fresh = make_traveler("eur-off-submit")
    set_preference(
        actor=fresh,
        currency="EUR",
        enabled=True,
        country="AE",
        expected_revision=0,
    )
    fresh_proof = upload_evidence(actor=fresh, upload=image_upload())
    new_method = TravelerPayoutMethod.objects.get(traveler=fresh, currency="EUR")
    set_manual_eur_switch(False)
    with pytest.raises(ManualEurPayoutsDisabled) as exc:
        submit_eur_manual_profile(
            actor=fresh,
            expected_revision=new_method.revision,
            first_name="QA",
            last_name="Synthetic",
            bank_country="AE",
            iban=make_iban("AE"),
            bic=make_bic("AE"),
            bank_name="Synthetic Bank",
            proof_reference=fresh_proof.public_reference,
        )
    assert type(exc.value).code == "manual_eur_payouts_disabled"

    set_manual_eur_switch(True)
    # A Stripe-declared EUR method cannot accept a manual profile.
    stripe = make_traveler("eur-stripe-submit")
    set_preference(
        actor=stripe,
        currency="EUR",
        enabled=True,
        country="FR",
        expected_revision=0,
    )
    stripe_method = TravelerPayoutMethod.objects.get(traveler=stripe, currency="EUR")
    stripe_proof = upload_evidence(actor=stripe, upload=image_upload())
    with pytest.raises(ValidationError):
        submit_eur_manual_profile(
            actor=stripe,
            expected_revision=stripe_method.revision,
            first_name="QA",
            last_name="Synthetic",
            bank_country="AE",
            iban=make_iban("AE"),
            bic=make_bic("AE"),
            bank_name="Synthetic Bank",
            proof_reference=stripe_proof.public_reference,
        )
    # Declaring a non-manual bank country is refused before touching the method.
    with pytest.raises(ValidationError):
        submit_eur_manual_profile(
            actor=fresh,
            expected_revision=new_method.revision,
            first_name="QA",
            last_name="Synthetic",
            bank_country="FR",
            iban="12345678",
            bic="TESTFRAD",
            bank_name="Synthetic Bank",
            proof_reference=fresh_proof.public_reference,
        )


def test_submit_eur_profile_api_and_payload_privacy(configured_h4):  # noqa: F811
    from rest_framework.test import APIClient

    traveler = make_traveler("eur-api")
    client = APIClient()
    client.force_authenticate(traveler)
    chosen = client.patch(
        "/api/payouts/methods",
        {
            "preference": "eur_only",
            "eur_revision": 0,
            "dzd_revision": 0,
            "country": "QA",
            "consent_policy": "payout_profile_v1",
        },
        format="json",
    )
    assert chosen.status_code == 200, chosen.data
    assert chosen.data["eur"]["rail"] == "manual"
    assert chosen.data["eur"]["manual_countries"] == list(MANUAL_EUR_COUNTRIES)
    assert chosen.data["eur"]["available_actions"] == ["configure_eur_manual"]
    proof = client.post(
        "/api/payouts/proofs", {"image": image_upload()}, format="multipart"
    )
    assert proof.status_code == 201
    iban = make_iban("QA")
    response = client.post(
        "/api/payouts/profiles/eur-manual",
        {
            "expected_revision": chosen.data["revisions"]["EUR"],
            "first_name": "QA",
            "last_name": "Synthetic",
            "bank_country": "QA",
            "iban": iban,
            "bic": make_bic("QA"),
            "bank_name": "Synthetic Bank",
            "proof_reference": proof.data["reference"],
            "consent_policy": "payout_profile_v1",
        },
        format="json",
    )
    assert response.status_code == 201, response.data
    assert response.data["mobile"]["state"] == "pending_review"
    assert response.data["mobile"]["rail"] == "manual"
    assert response.data["mobile"]["profile"]["iban_last_four"] == iban[-4:]
    assert response.data["mobile"]["profile"]["bank_country"] == "QA"
    assert response.data["mobile"]["available_actions"] == [
        "replace_eur_manual_profile"
    ]
    # Member payloads never carry the full account identifiers.
    body = json.dumps(response.data, default=str)
    methods = client.get("/api/payouts/methods")
    profile_read = client.get("/api/payouts/profiles/eur-manual")
    assert methods.status_code == 200 and profile_read.status_code == 200
    for payload in (
        body,
        json.dumps(methods.data, default=str),
        json.dumps(profile_read.data, default=str),
    ):
        for secret in (iban, make_bic("QA"), "Synthetic Bank"):
            assert secret not in payload


def test_review_manual_eur_profile_decisions(configured_h4):  # noqa: F811
    traveler, method, profile, admin, _reviewer, _proof = setup_manual_eur(
        "eur-review", approve=False
    )
    assert approved_profile(profile) is False
    review = review_profile(
        actor=admin, reference=profile.public_reference, decision="needs_attention"
    )
    assert review.status == "needs_attention"
    method.refresh_from_db()
    assert method.status == "needs_review"
    assert method.status_reason == "profile_correction_required"
    assert approved_profile(profile) is False

    review = review_profile(
        actor=admin, reference=profile.public_reference, decision="rejected"
    )
    assert review.status == "rejected"
    method.refresh_from_db()
    assert method.status_reason == "profile_rejected"
    assert approved_profile(profile) is False

    review = review_profile(
        actor=admin, reference=profile.public_reference, decision="approved"
    )
    assert review.status == "approved"
    method.refresh_from_db()
    assert method.status == "ready"
    assert method.status_reason == ""
    assert approved_profile(profile) is True

    values = reveal_profile(actor=admin, reference=profile.public_reference)
    assert set(values) == {
        "first_name",
        "last_name",
        "iban",
        "bic",
        "bank_name",
        "bank_country",
    }
    assert values["iban"] == make_iban("AE")
    assert values["bic"] == make_bic("AE")


# ---------------------------------------------------------------------------
# Funding and snapshot
# ---------------------------------------------------------------------------


def test_preflight_accepts_approved_manual_eur_and_snapshot_is_frozen(configured_h4):  # noqa: F811
    scenario, payout, method, profile, admin, capture = build_funded_manual_eur(
        "eur-fund"
    )
    assert payout.method == "manual"
    assert payout.payout_currency == "EUR"
    assert payout.payout_amount_exponent == 2
    assert payout.payout_amount_minor == payout.amount_eur_cents == 6000
    assert payout.fx_rate_micros is None
    assert payout.fx_source == ""
    assert payout.fx_settings_version_id is None
    assert payout.fx_source_attempt_id is None
    assert payout.fx_snapshot_at is None
    assert payout.stripe_account_id is None
    assert payout.dzd_profile_revision_id == profile.pk
    assert payout.block_reason == ""


def test_preflight_refuses_when_manual_eur_switch_is_off(configured_h4):  # noqa: F811
    scenario, method, profile, admin, reviewer, proof = make_manual_eur_scenario(
        "eur-fund-off", approve=True
    )
    order = scenario.balance_order()
    set_manual_eur_switch(False)
    with pytest.raises(FundingRefused) as exc:
        preflight(
            order=order,
            provider="stripe",
            mode="test",
            methods=order_methods(order, lock=True),
            sources=(),
        )
    assert exc.value.code == "manual_eur_payouts_disabled"


def test_snapshot_blocks_until_profile_approved(configured_h4):  # noqa: F811
    scenario, method, profile, admin, reviewer, proof = make_manual_eur_scenario(
        "eur-block", approve=False
    )
    capture = pending_test_capture(scenario.balance_order(), provider="stripe")
    assert reconcile_test_capture(capture) == "applied"
    payout = Payout.objects.get(deal=scenario.deal)
    assert payout.method == "manual"
    assert payout.payout_currency == "EUR"
    assert payout.payout_amount_exponent == 2
    assert payout.block_reason == "payout_setup_required"
    assert payout.dzd_profile_revision_id == profile.pk
    # Approving the profile clears the stored setup gate when release runs.
    review_profile(
        actor=admin, reference=profile.public_reference, decision="approved"
    )
    payout = deliver_and_release(scenario, payout)
    assert payout.status == "eligible"
    assert payout.block_reason == ""


# ---------------------------------------------------------------------------
# Execution
# ---------------------------------------------------------------------------


def test_manual_eur_execution_ledger_and_receipts(configured_h4):  # noqa: F811
    scenario, payout, method, profile, admin, capture = build_funded_manual_eur(
        "eur-exec"
    )
    payout = deliver_and_release(scenario, payout)
    assert payout.status == "eligible" and payout.block_reason == ""
    prepare(
        actor=admin,
        payout_id=payout.pk,
        expected_state_version=payout.state_version,
    )
    attempt = payout.attempts.get(sequence=1)
    assert attempt.currency == "EUR"
    assert attempt.rail == "manual"
    assert attempt.amount_eur_cents == 6000
    begin(actor=admin, payout_id=payout.pk, sequence=1)
    receipt = upload_evidence(
        actor=admin, upload=image_upload(), purpose="transfer_receipt"
    )
    sent = confirm(
        actor=admin,
        payout_id=payout.pk,
        sequence=1,
        evidence_reference=receipt.public_reference,
        confirmed=True,
    )
    assert sent.status == "sent"
    completed = upload_evidence(
        actor=admin, upload=image_upload(), purpose="transfer_receipt"
    )
    paid = confirm(
        actor=admin,
        payout_id=payout.pk,
        sequence=1,
        evidence_reference=completed.public_reference,
        confirmed=True,
        settled=True,
    )
    assert paid.status == "paid" and paid.paid_at is not None
    assert paid.attempts.get(sequence=1).manual_receipts.count() == 2
    assert (
        LedgerEntry.objects.filter(deal_id=scenario.deal.pk).aggregate(
            n=Sum("amount_eur_cents")
        )["n"]
        == 0
    )
    assert (
        LedgerEntry.objects.filter(
            deal_id=scenario.deal.pk, account="traveler_payable"
        ).aggregate(n=Sum("amount_eur_cents"))["n"]
        == 0
    )


def test_manual_eur_refuses_foreign_currency_source_provenance(configured_h4):  # noqa: F811
    scenario, payout, method, profile, admin, capture = build_funded_manual_eur(
        "eur-prov"
    )
    payout = deliver_and_release(scenario, payout)
    PaymentAttempt.objects.filter(pk=capture.pk).update(provider="mock")
    with pytest.raises(ValidationError, match="Frozen Stripe funding provenance"):
        prepare(
            actor=admin,
            payout_id=payout.pk,
            expected_state_version=payout.state_version,
        )


def test_manual_eur_refuses_fx_fields_in_gate(configured_h4):  # noqa: F811
    from types import SimpleNamespace

    from apps.finance import payout_manual

    now = timezone.now()
    payout = SimpleNamespace(
        snapshot_version=1,
        method="manual",
        payout_currency="EUR",
        provider_mode="test",
        block_reason="",
        amount_eur_cents=100,
        eligible_at=now,
        status="eligible",
        eligibility_basis="delivery_protection",
        deal=SimpleNamespace(),
        fx_rate_micros=260_000_000,
        fx_settings_version_id=None,
        fx_snapshot_at=None,
        fx_source_attempt_id=None,
        fx_source="",
        rounding_policy="",
        payout_amount_exponent=2,
        payout_amount_minor=100,
    )
    balance = SimpleNamespace(
        outstanding_eur_cents=0, refunded_eur_cents=0, credit_source_id=None
    )
    with override_settings(
        PAYMENTS_ENVIRONMENT="test", STRIPE_CONNECT_EXPECTED_MODE="test"
    ), patch.object(payout_manual, "assert_release_gate", return_value=None):
        with pytest.raises(ValidationError, match="Frozen settlement amount"):
            payout_manual._gate(payout, balance, [])


def test_stripe_execution_never_picks_a_manual_eur_payout(configured_h4):  # noqa: F811
    from apps.finance.payout_execution import PayoutBlocked, _assert_dispatchable
    from apps.finance.payout_sweeper import sweep_execution

    scenario, payout, *_ = build_funded_manual_eur("eur-stripe-rail")
    payout = deliver_and_release(scenario, payout)
    with pytest.raises(PayoutBlocked) as exc:
        _assert_dispatchable(payout)
    assert exc.value.code == "rail"
    from apps.finance.tests.payout_execution_harness import (
        H3_SETTINGS,
        authorise_auto_stripe,
    )

    authorise_auto_stripe(True)
    with override_settings(**H3_SETTINGS):
        sweep_execution()
    assert not ScheduledJob.objects.filter(
        kind=ScheduledJob.Kind.PAYOUT_EXECUTE,
        key=f"payout_execute:{payout.pk}",
    ).exists()


# ---------------------------------------------------------------------------
# Database constraints
# ---------------------------------------------------------------------------


def _user_for_constraints(prefix: str):
    return make_traveler(prefix)


def test_db_refuses_wrong_method_and_version_pairings(configured_h4):  # noqa: F811
    traveler = _user_for_constraints("eur-db-method")
    with pytest.raises(DatabaseError), transaction.atomic():
        TravelerPayoutMethod.objects.create(
            traveler=traveler, method="stripe_connect", currency="DZD"
        )
    method = TravelerPayoutMethod.objects.create(
        traveler=traveler, method="manual", currency="EUR"
    )
    with pytest.raises(DatabaseError), transaction.atomic():
        TravelerPayoutMethod.objects.create(
            traveler=traveler, method="manual", currency="EUR"
        )
    with pytest.raises(DatabaseError), transaction.atomic():
        PayoutMethodVersion.objects.create(
            method=method,
            sequence=1,
            rail="manual",
            currency="USD",
            policy_version="payout_profile_v1",
            consent_at=timezone.now(),
            content_hash="x",
        )
    with pytest.raises(DatabaseError), transaction.atomic():
        PayoutMethodVersion.objects.create(
            method=method,
            sequence=2,
            rail="stripe_transfer",
            currency="DZD",
            policy_version="payout_profile_v1",
            consent_at=timezone.now(),
            content_hash="x",
        )
    # Manual EUR with a Stripe account violates the pairing guard.
    from apps.finance.models import StripePayoutAccount

    account = StripePayoutAccount.objects.create(
        traveler=traveler,
        platform_id="acct_platform",
        provider_account_id="acct_db",
        provider_mode="test",
        declared_country="FR",
        creation_operation_key="eur-db-account",
    )
    with pytest.raises(DatabaseError), transaction.atomic():
        PayoutMethodVersion.objects.create(
            method=method,
            sequence=3,
            rail="manual",
            currency="EUR",
            stripe_account=account,
            policy_version="payout_profile_v1",
            consent_at=timezone.now(),
            content_hash="x",
        )


def test_db_refuses_wrong_attempt_and_snapshot_pairings(configured_h4):  # noqa: F811
    with override_settings(PAYOUT_PROFILES_ENABLED=False):
        scenario = build_scenario(prefix="eur-db-snapshot")
        deal = scenario.accept()
    traveler = scenario.traveler
    method = TravelerPayoutMethod.objects.create(
        traveler=traveler, method="manual", currency="EUR"
    )
    version = PayoutMethodVersion.objects.create(
        method=method,
        sequence=1,
        rail="manual",
        currency="EUR",
        policy_version="payout_profile_v1",
        consent_at=timezone.now(),
        content_hash="x",
    )
    base = dict(
        deal=deal,
        traveler=traveler,
        amount_eur_cents=100,
        funded_amount_eur_cents=100,
        snapshot_version=1,
        snapshot_at=timezone.now(),
        method_version=version,
        active_instruction_version=version,
        provider_mode="test",
        payout_currency="EUR",
        payout_amount_exponent=2,
        payout_amount_minor=100,
    )
    with pytest.raises(DatabaseError), transaction.atomic():
        Payout.objects.create(
            **{**base, "method": "manual", "fx_rate_micros": 260_000_000}
        )
    with pytest.raises(DatabaseError), transaction.atomic():
        Payout.objects.create(
            **{**base, "method": "manual", "fx_source": "business_settings"}
        )
    with pytest.raises(DatabaseError), transaction.atomic():
        Payout.objects.create(
            **{**base, "method": "manual", "payout_amount_exponent": 0}
        )
    # Allowed manual EUR snapshot row, then attempt pairing guards.
    payout = Payout.objects.create(**{**base, "method": "manual"})
    with pytest.raises(DatabaseError), transaction.atomic():
        PayoutAttempt.objects.create(
            payout=payout,
            sequence=1,
            instruction_version=version,
            amount_eur_cents=100,
            currency="USD",
            rail="manual",
            provider_mode="test",
            idempotency_key="eur-db-attempt-usd",
            request_fingerprint="x",
        )
    with pytest.raises(DatabaseError), transaction.atomic():
        PayoutAttempt.objects.create(
            payout=payout,
            sequence=2,
            instruction_version=version,
            amount_eur_cents=100,
            currency="DZD",
            rail="stripe_transfer",
            provider_mode="test",
            idempotency_key="eur-db-attempt-stripe-dzd",
            request_fingerprint="x",
        )
    PayoutAttempt.objects.create(
        payout=payout,
        sequence=3,
        instruction_version=version,
        amount_eur_cents=100,
        currency="EUR",
        rail="manual",
        provider_mode="test",
        idempotency_key="eur-db-attempt-ok",
        request_fingerprint="x",
    )


def test_db_refuses_wrong_profile_currency_fields(configured_h4):  # noqa: F811
    traveler = _user_for_constraints("eur-db-profile")
    method = TravelerPayoutMethod.objects.create(
        traveler=traveler, method="manual", currency="EUR"
    )
    proof = upload_evidence(actor=traveler, upload=image_upload())
    base = dict(
        method=method,
        sequence=1,
        first_name_encrypted="x",
        last_name_encrypted="x",
        account_fingerprint="f" * 64,
        evidence=proof,
    )
    with pytest.raises(DatabaseError), transaction.atomic():
        DzdPayoutProfileRevision.objects.create(
            **{
                **base,
                "currency": "EUR",
                "bank_country": "AE",
                "iban_encrypted": "",
                "bic_encrypted": "b",
                "bank_name_encrypted": "n",
                "iban_last_four": "1234",
            }
        )
    with pytest.raises(DatabaseError), transaction.atomic():
        DzdPayoutProfileRevision.objects.create(
            **{
                **base,
                "currency": "EUR",
                "bank_country": "AE",
                "iban_encrypted": "i",
                "bic_encrypted": "b",
                "bank_name_encrypted": "n",
                "iban_last_four": "1234",
                "ccp_number_encrypted": "should-be-empty",
            }
        )
    with pytest.raises(DatabaseError), transaction.atomic():
        DzdPayoutProfileRevision.objects.create(
            **{
                **base,
                "currency": "DZD",
                "ccp_number_encrypted": "1",
                "ccp_key_encrypted": "12",
                "rip_encrypted": "20",
                "iban_encrypted": "should-be-empty",
            }
        )
    with pytest.raises(DatabaseError), transaction.atomic():
        DzdPayoutProfileRevision.objects.create(
            **{
                **base,
                "currency": "DZD",
                "ccp_number_encrypted": "",
                "ccp_key_encrypted": "12",
                "rip_encrypted": "20",
            }
        )
