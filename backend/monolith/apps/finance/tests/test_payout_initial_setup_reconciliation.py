"""Funded empty DZD setup, later approval, and settlement presenter contracts."""

from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from io import StringIO
import json

import pytest
from django.core.exceptions import PermissionDenied, ValidationError
from django.core.management import call_command
from django.db import connection, connections, transaction
from django.test import Client, override_settings
from django.urls import reverse
from django.utils import timezone

from apps.admin_panel.console_manual_presenter import manual_view
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import assign_admin_roles
from apps.core.financial_locks import lock_deal_lifecycle
from apps.deals.models import Deal
from apps.disputes.models import Dispute
from apps.finance.models import (
    Payout,
    PayoutAttempt,
    PayoutInstructionAmendment,
    PayoutProfileReview,
)
from apps.finance.payout_domain import open_hold
from apps.finance.payout_evidence import upload_evidence
from apps.finance.payout_manual import begin, confirm, prepare
from apps.finance.payout_manual_api import projection as manual_api_projection
from apps.finance.payout_manual_profiles import (
    _record_profile_review,
    approved_profile,
    review_profile,
)
from apps.finance.payout_mobile import payout_status
from apps.finance.payout_profiles import (
    assign_identity_review,
    attest_identity,
    revoke_identity,
    set_preference,
    submit_dzd_profile,
    submit_eur_manual_profile,
)
from apps.finance.payout_setup_reconciliation import (
    UNAPPROVED_CORRECTION_REASON,
    complete_initial_dzd_setup,
    initial_setup_reason,
    pending_setup_rechecks,
    release_after_profile_approval,
    setup_required_payouts,
)
from apps.finance.settlement import apply_settlement, plan_settlement, read_deal_money
from .factories import (
    build_scenario,
    ccp_rip,
    pending_test_capture,
    posting_order_for,
    reconcile_test_capture,
)
from .test_phase8fh4_manual import configured_h4, image_upload  # noqa: F401
from apps.admin_panel.tests.two_step_helpers import staff_login


pytestmark = [
    pytest.mark.django_db,
    pytest.mark.usefixtures("configured_h4", "simulated_stripe"),
]


def funded_placeholder(prefix):
    with override_settings(PAYOUT_PROFILES_ENABLED=False):
        scenario = build_scenario(
            prefix=prefix, reward_eur_cents=6000, open_request=False
        )
    assign_admin_roles(scenario.admin, ["finance"])
    scenario.traveler.role = "traveler"
    scenario.traveler.save(update_fields=["role"])
    method = set_preference(
        actor=scenario.traveler, currency="DZD", enabled=True, expected_revision=0
    )
    posting = posting_order_for(scenario.delivery_request)
    capture = pending_test_capture(posting, provider="chargily")
    assert reconcile_test_capture(capture) == "applied"
    scenario.delivery_request.refresh_from_db()
    scenario.accept()
    payout = Payout.objects.get(deal=scenario.deal)
    assert payout.active_instruction_version.dzd_profile_revision_id is None
    assert payout.block_reason == "payout_setup_required"
    return scenario, payout, method


def submit_initial(scenario, method):
    proof = upload_evidence(actor=scenario.traveler, upload=image_upload())
    method = submit_dzd_profile(
        actor=scenario.traveler,
        expected_revision=method.revision,
        first_name="QA",
        last_name="Synthetic",
        ccp_number="1111111111",
        ccp_key="11",
        rip=ccp_rip("1111111111"),
        proof_reference=proof.public_reference,
    )
    assign_admin_roles(scenario.outsider, ["trust_verification"])
    assignment = assign_identity_review(
        actor=scenario.admin,
        traveler_id=scenario.traveler.pk,
        reviewer_id=scenario.outsider.pk,
    )
    attest_identity(
        actor=scenario.outsider,
        assignment_reference=assignment.public_reference,
        given_name="QA",
        family_name="Synthetic",
    )
    return method.current_version.dzd_profile_revision


def approved_dzd_profile_scenario(prefix):
    """A funded dinar deal whose manual profile was approved before funding."""

    with override_settings(PAYOUT_PROFILES_ENABLED=False):
        scenario = build_scenario(
            prefix=prefix, reward_eur_cents=6000, open_request=False
        )
    assign_admin_roles(scenario.admin, ["finance"])
    scenario.traveler.role = "traveler"
    scenario.traveler.save(update_fields=["role"])
    method = set_preference(
        actor=scenario.traveler, currency="DZD", enabled=True, expected_revision=0
    )
    profile = submit_initial(scenario, method)
    review_profile(
        actor=scenario.admin, reference=profile.public_reference, approve=True
    )
    posting = posting_order_for(scenario.delivery_request)
    capture = pending_test_capture(posting, provider="chargily")
    assert reconcile_test_capture(capture) == "applied"
    scenario.delivery_request.refresh_from_db()
    scenario.accept()
    payout = Payout.objects.get(deal=scenario.deal)
    return scenario, payout, profile


def complete_delivery(scenario):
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
    from apps.finance.payout_release import evaluate_payout_release

    evaluate_payout_release(deal_id=scenario.deal.pk)


def award_compensation(scenario, key):
    with transaction.atomic():
        aggregate = lock_deal_lifecycle(scenario.deal.pk)
        money = read_deal_money(aggregate.deal)
        plan = plan_settlement(
            money=money,
            sender_refund_eur_cents=money.collected_eur_cents // 2,
            traveler_payout_eur_cents=3000,
        )
        apply_settlement(
            plan=plan,
            settlement_key=key,
            refund_reason="sender_cancellation",
            note="Synthetic compensation",
            actor_id=scenario.admin.pk,
        )


def test_later_first_approval_reconciles_and_keeps_funding_economics():
    scenario, payout, method = funded_placeholder("initial-later")
    old = payout.active_instruction_version_id
    money = (payout.amount_eur_cents, payout.payout_amount_minor, payout.fx_rate_micros)
    complete_delivery(scenario)
    profile = submit_initial(scenario, method)
    before = manual_view(Payout.objects.get(pk=payout.pk), user=scenario.admin)
    assert not before["destination"]["present"]
    assert not before["proof"]["present"]
    assert before["destination"]["setup_followup"]["status"] == "Awaiting approval"
    review_profile(
        actor=scenario.admin, reference=profile.public_reference, approve=True
    )
    payout.refresh_from_db()
    assert payout.method_version_id == old
    assert payout.dzd_profile_revision_id is None
    assert payout.active_instruction_version_id == profile.method.current_version_id
    assert payout.status == "eligible" and payout.block_reason == ""
    assert (
        payout.amount_eur_cents,
        payout.payout_amount_minor,
        payout.fx_rate_micros,
    ) == money
    amendment = payout.instruction_amendments.get()
    assert (amendment.old_version_id, amendment.new_version_id) == (
        old,
        payout.active_instruction_version_id,
    )
    assert amendment.reason_code == "initial_payout_setup_completed"
    after = manual_view(payout, user=scenario.admin)
    assert after["destination"]["present"] and after["proof"]["present"]
    assert after["destination"]["ccp_masked"] == "•••• 1111"


def test_admin_detail_distinguishes_current_method_from_frozen_instruction(settings):
    scenario, payout, method = funded_placeholder("initial-detail")
    profile = submit_initial(scenario, method)
    client = Client()
    staff_login(client, scenario.admin)
    url = reverse("admin_console:payout-detail", args=[payout.pk])
    with override_settings(
        STORAGES={
            **settings.STORAGES,
            "staticfiles": {
                "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
            },
        }
    ):
        before = client.get(url).content.decode()
        assert "Destination setup was incomplete when this payout was funded" in before
        assert "Traveler's current DZD method" in before
        assert "Awaiting approval" in before
        assert "•••• 1111" not in before
        review_profile(
            actor=scenario.admin, reference=profile.public_reference, approve=True
        )
        after = client.get(url).content.decode()
    assert (
        "approved initial setup was attached through an audited reconciliation" in after
    )
    assert "•••• 1111" in after
    assert "crossed cheque" in after.lower()
    assert "1111111111" not in after


def test_rejected_and_correction_profiles_stay_unbound():
    for index, decision in enumerate(("rejected", "needs_attention")):
        scenario, payout, method = funded_placeholder(f"initial-{index}")
        profile = submit_initial(scenario, method)
        review_profile(
            actor=scenario.admin, reference=profile.public_reference, decision=decision
        )
        payout.refresh_from_db()
        assert payout.block_reason == "payout_setup_required"
        assert payout.active_instruction_version_id == payout.method_version_id
        assert not payout.instruction_amendments.exists()


def test_corrected_revision_reconciles_only_after_approval():
    scenario, payout, method = funded_placeholder("initial-correction")
    profile = submit_initial(scenario, method)
    review_profile(
        actor=scenario.admin,
        reference=profile.public_reference,
        decision="needs_attention",
    )
    method.refresh_from_db()
    corrected = submit_initial(scenario, method)
    payout.refresh_from_db()
    assert payout.active_instruction_version_id == payout.method_version_id
    review_profile(
        actor=scenario.admin, reference=corrected.public_reference, approve=True
    )
    payout.refresh_from_db()
    assert payout.active_instruction_version_id == corrected.method.current_version_id
    assert payout.instruction_amendments.count() == 1


def test_reapproval_is_idempotent_and_real_destination_never_rebinds():
    scenario, payout, method = funded_placeholder("initial-replay")
    profile = submit_initial(scenario, method)
    review_profile(
        actor=scenario.admin, reference=profile.public_reference, approve=True
    )
    event_count = payout.events.count()
    review_count = profile.reviews.count()
    review_profile(
        actor=scenario.admin, reference=profile.public_reference, approve=True
    )
    assert profile.reviews.count() == review_count
    release_after_profile_approval(profile=profile, actor=scenario.admin)
    assert (
        complete_initial_dzd_setup(payout_id=payout.pk, actor=scenario.admin)
        == "already_reconciled"
    )
    assert payout.events.count() == event_count
    assert PayoutInstructionAmendment.objects.filter(payout=payout).count() == 1

    later = upload_evidence(actor=scenario.traveler, upload=image_upload())
    method.refresh_from_db()
    changed = submit_dzd_profile(
        actor=scenario.traveler,
        expected_revision=method.revision,
        first_name="QA",
        last_name="Synthetic",
        ccp_number="2222222222",
        ccp_key="22",
        rip=ccp_rip("2222222222"),
        proof_reference=later.public_reference,
    )
    review_profile(
        actor=scenario.admin,
        reference=changed.current_version.dzd_profile_revision.public_reference,
        approve=True,
    )
    payout.refresh_from_db()
    assert (
        payout.active_instruction_version_id
        == profile.method.versions.get(dzd_profile_revision=profile).pk
    )
    assert payout.instruction_amendments.count() == 1


def test_approved_profile_before_funding_needs_no_reconciliation():
    _, payout, profile = approved_dzd_profile_scenario("initial-before")
    assert payout.active_instruction_version_id == payout.method_version_id
    assert payout.dzd_profile_revision_id == profile.pk
    assert not payout.instruction_amendments.exists()


def test_cancellation_award_uses_settlement_gate_and_presenter():
    scenario, payout, _ = approved_dzd_profile_scenario("initial-comp")
    award_compensation(scenario, "initial-comp-award")
    payout.refresh_from_db()
    assert payout.eligibility_basis == "cancellation_compensation"
    view = manual_view(payout, user=scenario.admin)
    codes = {row["code"] for row in view["blockers"]}
    assert "delivery_unconfirmed" not in codes
    assert "balance_order_missing" not in codes
    assert "funding_unsettled" not in codes
    prepare(
        actor=scenario.admin,
        payout_id=payout.pk,
        expected_state_version=payout.state_version,
    )


def test_placeholder_cancellation_compensation_becomes_eligible_after_approval():
    scenario, payout, method = funded_placeholder("initial-comp-later")
    award_compensation(scenario, "initial-comp-later-award")
    payout.refresh_from_db()
    assert payout.eligibility_basis == "cancellation_compensation"
    assert payout.status == "blocked" and payout.block_reason == "payout_setup_required"
    profile = submit_initial(scenario, method)
    review_profile(
        actor=scenario.admin, reference=profile.public_reference, approve=True
    )
    payout.refresh_from_db()
    assert payout.status == "eligible" and payout.block_reason == ""
    assert payout.active_instruction_version_id == profile.method.current_version_id
    codes = {
        row["code"] for row in manual_view(payout, user=scenario.admin)["blockers"]
    }
    assert "delivery_unconfirmed" not in codes
    assert "balance_order_missing" not in codes


def test_repair_command_dry_run_then_audited_execution():
    scenario, payout, method = funded_placeholder("initial-repair")
    complete_delivery(scenario)
    profile = submit_initial(scenario, method)
    _record_profile_review(
        actor=scenario.admin, reference=profile.public_reference, approve=True
    )
    output = StringIO()
    call_command("reconcile_initial_dzd_setup", stdout=output)
    inventory = json.loads(output.getvalue())
    assert inventory["candidates"] == 1
    assert inventory["travelers"] == 1
    assert inventory["approved_current"] == 1
    assert inventory["results"] == {"safe_to_reconcile": 1}
    assert not inventory["mutations"]
    assert "1111111111" not in output.getvalue()
    assert not payout.instruction_amendments.exists()
    output = StringIO()
    call_command(
        "reconcile_initial_dzd_setup",
        execute=True,
        actor_id=scenario.admin.pk,
        stdout=output,
    )
    payout.refresh_from_db()
    assert json.loads(output.getvalue())["reconciled"] == 1
    assert payout.status == "eligible" and payout.block_reason == ""


@pytest.mark.django_db(transaction=True)
def test_parallel_reconciliation_creates_one_amendment():
    if connection.vendor != "postgresql":
        pytest.skip("PostgreSQL row-lock race")
    from .test_phase8fh3_concurrency import _seed_admin_roles, _seed_settings

    _seed_settings()
    _seed_admin_roles()
    scenario, payout, method = funded_placeholder("initial-race")
    profile = submit_initial(scenario, method)
    _record_profile_review(
        actor=scenario.admin, reference=profile.public_reference, approve=True
    )

    # Two release workers see the same approved profile and empty funded slot.
    def replay(_):
        connections.close_all()
        try:
            return complete_initial_dzd_setup(payout_id=payout.pk, actor=scenario.admin)
        finally:
            connections.close_all()

    with ThreadPoolExecutor(max_workers=2) as workers:
        assert sorted(workers.map(replay, range(2))) == [
            "already_reconciled",
            "reconciled",
        ]
    assert payout.instruction_amendments.count() == 1


# ---------------------------------------------------------------------------
# Never-approved manual profile replaced by an approved correction (B1)
# ---------------------------------------------------------------------------


def _submit_dzd_revision(scenario, method, *, ccp="2222222222", key="22"):
    method.refresh_from_db()
    proof = upload_evidence(actor=scenario.traveler, upload=image_upload())
    method = submit_dzd_profile(
        actor=scenario.traveler,
        expected_revision=method.revision,
        first_name="QA",
        last_name="Synthetic",
        ccp_number=ccp,
        ccp_key=key,
        rip=ccp_rip(ccp, key),
        proof_reference=proof.public_reference,
    )
    return method, method.current_version.dzd_profile_revision


def _submit_eur_revision(scenario, method, *, digits="987654321"):
    from .test_manual_eur_payouts import _iban_rest, make_bic, make_iban

    method.refresh_from_db()
    proof = upload_evidence(actor=scenario.traveler, upload=image_upload())
    iban = make_iban("AE", _iban_rest("AE", digits))
    method = submit_eur_manual_profile(
        actor=scenario.traveler,
        expected_revision=method.revision,
        first_name="QA",
        last_name="Synthetic",
        bank_country="AE",
        iban=iban,
        bic=make_bic("AE"),
        bank_name="Synthetic Bank",
        proof_reference=proof.public_reference,
    )
    return method, method.current_version.dzd_profile_revision, iban


def _funded_unapproved_dzd(prefix, *, delivered=True):
    with override_settings(PAYOUT_PROFILES_ENABLED=False):
        scenario = build_scenario(
            prefix=prefix, reward_eur_cents=6000, open_request=False
        )
    assign_admin_roles(scenario.admin, ["finance"])
    scenario.traveler.role = "traveler"
    scenario.traveler.save(update_fields=["role"])
    method = set_preference(
        actor=scenario.traveler, currency="DZD", enabled=True, expected_revision=0
    )
    first = submit_initial(scenario, method)
    method.refresh_from_db()
    posting = posting_order_for(scenario.delivery_request)
    capture = pending_test_capture(posting, provider="chargily")
    assert reconcile_test_capture(capture) == "applied"
    scenario.delivery_request.refresh_from_db()
    scenario.accept()
    payout = Payout.objects.get(deal=scenario.deal)
    assert payout.dzd_profile_revision_id == first.pk
    assert payout.block_reason == "payout_setup_required"
    if delivered:
        complete_delivery(scenario)
        payout.refresh_from_db()
    return scenario, payout, method, first


@pytest.mark.parametrize("first_decision", ["needs_attention", "rejected"])
def test_eur_unapproved_correction_moves_payout_and_blocks_old_approval(
    settings, first_decision
):
    from .test_manual_eur_payouts import _setup_manual_eur_on, deliver_and_release
    from .factories import pay_posting_in_full

    with override_settings(PAYOUT_PROFILES_ENABLED=False):
        scenario = build_scenario(
            prefix=f"b1-eur-{first_decision}", open_request=False, reward_eur_cents=6000
        )
    scenario.traveler.role = "traveler"
    scenario.traveler.save(update_fields=["role"])
    assign_admin_roles(scenario.admin, ["finance"])
    assign_admin_roles(scenario.outsider, ["trust_verification"])
    _traveler, method, first, admin, _reviewer, _proof = _setup_manual_eur_on(
        scenario.traveler, scenario.admin, scenario.outsider, approve=False
    )
    pay_posting_in_full(scenario.delivery_request)
    scenario.accept()
    payout = Payout.objects.get(deal=scenario.deal)
    old_version_id = payout.active_instruction_version_id
    snapshot = (
        payout.method_version_id,
        payout.dzd_profile_revision_id,
        payout.amount_eur_cents,
        payout.payout_amount_minor,
        payout.fx_rate_micros,
    )
    review_profile(
        actor=admin, reference=first.public_reference, decision=first_decision
    )
    method, second, second_iban = _submit_eur_revision(scenario, method)
    payout = deliver_and_release(scenario, payout)
    assert payout.status == "blocked" and payout.block_reason == "payout_setup_required"
    assert payout.active_instruction_version_id == old_version_id

    # While the correction waits for review, the payout stays blocked and the
    # old revision cannot be approved from the domain or the payout console page.
    with pytest.raises(ValidationError) as exc:
        review_profile(actor=admin, reference=first.public_reference, approve=True)
    assert exc.value.code == "profile_revision_superseded"
    client = Client()
    staff_login(client, type(admin).objects.get(pk=admin.pk))
    url = reverse("admin_console:payout-detail", args=[payout.pk])
    with override_settings(
        STORAGES={
            **settings.STORAGES,
            "staticfiles": {
                "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
            },
        }
    ):
        before_html = client.get(url).content.decode()
        assert 'value="review"' not in before_html
        assert "Awaiting approval" in before_html
        assert "applies to future payouts only" not in before_html
        client.post(url, {"action": "review"})
        payout.refresh_from_db()
        assert payout.status == "blocked"
        assert payout.active_instruction_version_id == old_version_id

        # Approving the corrected revision moves the payout once and updates every reader.
        review_profile(actor=admin, reference=second.public_reference, approve=True)
        payout.refresh_from_db()
        assert payout.active_instruction_version_id == method.current_version_id
        assert (
            payout.method_version_id,
            payout.dzd_profile_revision_id,
            payout.amount_eur_cents,
            payout.payout_amount_minor,
            payout.fx_rate_micros,
        ) == snapshot
        assert payout.status == "eligible" and payout.block_reason == ""

        amendment = payout.instruction_amendments.get()
        assert amendment.reason_code == UNAPPROVED_CORRECTION_REASON
        assert (amendment.old_version_id, amendment.new_version_id) == (
            old_version_id,
            method.current_version_id,
        )
        assert payout.events.filter(reason_code=UNAPPROVED_CORRECTION_REASON).count() == 1
        audit = AdminAuditLog.objects.get(action="payout.unapproved_profile_replaced")
        assert audit.before["old_version"] == old_version_id
        assert audit.after["old_version"] == old_version_id
        assert audit.after["new_version"] == method.current_version_id

        assert approved_profile(second, funded_payout=payout) is True
        assert approved_profile(first, funded_payout=payout) is False

        view = manual_view(Payout.objects.get(pk=payout.pk), user=admin)
        assert view["destination"]["iban_masked"] == f"•••• {second_iban[-4:]}"
        assert view["destination"]["unapproved_profile_replaced"] is True
        assert view["destination"]["newer_version"] is None
        assert view["may"]["review"] is False
        after_html = client.get(url).content.decode()
        assert f"•••• {second_iban[-4:]}" in after_html
        assert "never approved; this approved corrected account" in after_html

    api = manual_api_projection(payout)
    assert api["profile"] == str(second.public_reference)
    assert api["iban_last_four"] == second_iban[-4:]
    mobile = payout_status(payout)
    assert mobile["display_state"] == "ready"
    assert mobile["blocking_reason"] is None

    prepare(actor=admin, payout_id=payout.pk, expected_state_version=payout.state_version)
    attempt = payout.attempts.get()
    assert attempt.instruction_version_id == method.current_version_id
    begin(actor=admin, payout_id=payout.pk, sequence=1)
    receipt = upload_evidence(
        actor=admin, upload=image_upload(), purpose="transfer_receipt"
    )
    confirm(
        actor=admin,
        payout_id=payout.pk,
        sequence=1,
        evidence_reference=receipt.public_reference,
        confirmed=True,
        settled=True,
    )
    payout.refresh_from_db()
    assert payout.status == "paid"


def test_dzd_second_correction_moves_once_and_later_change_stays_bound():
    scenario, payout, method, first = _funded_unapproved_dzd("b1-dzd-three")
    old_version_id = payout.active_instruction_version_id
    review_profile(
        actor=scenario.admin,
        reference=first.public_reference,
        decision="needs_attention",
    )
    method, second = _submit_dzd_revision(scenario, method, ccp="2222222222", key="22")
    review_profile(
        actor=scenario.admin,
        reference=second.public_reference,
        decision="rejected",
    )
    method, third = _submit_dzd_revision(scenario, method, ccp="3333333333", key="33")
    payout.refresh_from_db()
    assert payout.status == "blocked" and payout.block_reason == "payout_setup_required"
    assert payout.active_instruction_version_id == old_version_id

    review_profile(
        actor=scenario.admin, reference=third.public_reference, approve=True
    )
    payout.refresh_from_db()
    assert payout.status == "eligible" and payout.block_reason == ""
    assert payout.active_instruction_version_id == method.current_version_id
    amendment = payout.instruction_amendments.get()
    assert amendment.reason_code == UNAPPROVED_CORRECTION_REASON
    assert (amendment.old_version_id, amendment.new_version_id) == (
        old_version_id,
        method.current_version_id,
    )
    assert manual_api_projection(payout)["ccp_last_four"] == "3333"
    assert payout_status(payout)["display_state"] == "ready"

    # Once moved onto an approved destination, a later profile change never rebinds it.
    method, fourth = _submit_dzd_revision(scenario, method, ccp="4444444444", key="44")
    review_profile(
        actor=scenario.admin, reference=fourth.public_reference, approve=True
    )
    payout.refresh_from_db()
    assert payout.active_instruction_version_id == amendment.new_version_id
    assert payout.instruction_amendments.count() == 1


@pytest.mark.parametrize(
    "after_approval", ["rejected", "needs_attention", "revoked", "superseded"]
)
def test_previously_approved_revision_never_qualifies(after_approval):
    if after_approval == "superseded":
        scenario, payout, method, first = _funded_unapproved_dzd(
            "b1-prev-superseded", delivered=False
        )
        review_profile(
            actor=scenario.admin, reference=first.public_reference, approve=True
        )
        assignment = assign_identity_review(
            actor=scenario.admin,
            traveler_id=scenario.traveler.pk,
            reviewer_id=scenario.outsider.pk,
        )
        attest_identity(
            actor=scenario.outsider,
            assignment_reference=assignment.public_reference,
            given_name="QA",
            family_name="Synthetic",
        )
    else:
        scenario, payout, first = approved_dzd_profile_scenario(
            f"b1-prev-{after_approval}"
        )
        method = first.method
        identity = first.reviews.get().identity_attestation
        if after_approval in ("rejected", "needs_attention"):
            review_profile(
                actor=scenario.admin,
                reference=first.public_reference,
                decision=after_approval,
            )
        else:
            revoke_identity(
                actor=scenario.outsider,
                attestation_reference=identity.public_reference,
                reason_code="synthetic",
            )
            assignment = assign_identity_review(
                actor=scenario.admin,
                traveler_id=scenario.traveler.pk,
                reviewer_id=scenario.outsider.pk,
            )
            attest_identity(
                actor=scenario.outsider,
                assignment_reference=assignment.public_reference,
                given_name="QA",
                family_name="Synthetic",
            )
    old_version_id = payout.active_instruction_version_id
    complete_delivery(scenario)
    payout.refresh_from_db()
    assert payout.status == "blocked" and payout.block_reason == "payout_setup_required"
    method, second = _submit_dzd_revision(scenario, method, ccp="5555555555", key="55")
    assert payout.pk not in setup_required_payouts().values_list("pk", flat=True)
    review_profile(
        actor=scenario.admin, reference=second.public_reference, approve=True
    )
    payout.refresh_from_db()
    assert payout.active_instruction_version_id == old_version_id
    assert not payout.instruction_amendments.exists()
    assert (
        initial_setup_reason(payout, second.method) == "previous_profile_was_approved"
    )


def test_cancelled_attempt_refuses_replacement():
    scenario, payout, method, first = _funded_unapproved_dzd("b1-attempt")
    review_profile(
        actor=scenario.admin,
        reference=first.public_reference,
        decision="needs_attention",
    )
    method, second = _submit_dzd_revision(scenario, method)
    _record_profile_review(
        actor=scenario.admin, reference=second.public_reference, approve=True
    )
    PayoutAttempt.objects.create(
        payout=payout,
        sequence=1,
        instruction_version=payout.active_instruction_version,
        amount_eur_cents=payout.amount_eur_cents,
        currency=payout.payout_currency,
        rail="manual",
        provider_mode=payout.provider_mode,
        operator=scenario.admin,
        status="cancelled",
        idempotency_key=f"b1-cancelled:{payout.pk}",
        request_fingerprint="b1-cancelled",
    )
    assert (
        complete_initial_dzd_setup(payout_id=payout.pk, actor=scenario.admin)
        == "payout_attempt_exists"
    )
    payout.refresh_from_db()
    assert payout.active_instruction_version_id == payout.method_version_id


def test_crash_recovery_command_and_idempotency_for_replacement():
    scenario, payout, method, first = _funded_unapproved_dzd("b1-recover")
    review_profile(
        actor=scenario.admin,
        reference=first.public_reference,
        decision="needs_attention",
    )
    method, second = _submit_dzd_revision(scenario, method)
    _record_profile_review(
        actor=scenario.admin, reference=second.public_reference, approve=True
    )
    output = StringIO()
    call_command("reconcile_initial_dzd_setup", stdout=output)
    dry = json.loads(output.getvalue())
    assert dry["candidates"] == 1
    assert dry["results"] == {"safe_to_reconcile": 1}
    assert not dry["mutations"]

    assert (
        complete_initial_dzd_setup(payout_id=payout.pk, actor=scenario.admin)
        == "reconciled"
    )
    payout.refresh_from_db()
    assert payout.pk in pending_setup_rechecks().values_list("pk", flat=True)
    output = StringIO()
    call_command(
        "reconcile_initial_dzd_setup",
        execute=True,
        actor_id=scenario.admin.pk,
        stdout=output,
    )
    payout.refresh_from_db()
    assert payout.status == "eligible" and payout.block_reason == ""
    event_count = payout.events.count()
    release_after_profile_approval(profile=second, actor=scenario.admin)
    assert (
        complete_initial_dzd_setup(payout_id=payout.pk, actor=scenario.admin)
        == "already_reconciled"
    )
    assert payout.events.count() == event_count
    assert payout.instruction_amendments.count() == 1


@pytest.mark.parametrize("gate", ["hold", "dispute", "protection"])
def test_gates_are_evaluated_separately_after_replacement(gate):
    scenario, payout, method, first = _funded_unapproved_dzd(
        f"b1-gate-{gate}", delivered=(gate != "protection")
    )
    if gate == "hold":
        open_hold(
            actor=scenario.admin,
            payout_id=payout.pk,
            kind="manual",
            reason_code="compliance",
            source_reference=f"b1-{gate}",
        )
    elif gate == "dispute":
        Dispute.objects.create(
            deal=scenario.deal,
            opened_by=scenario.sender,
            opened_by_role="sender",
            category="other",
            reason_text="Synthetic dispute",
        )
    review_profile(
        actor=scenario.admin,
        reference=first.public_reference,
        decision="needs_attention",
    )
    method, second = _submit_dzd_revision(scenario, method)
    review_profile(
        actor=scenario.admin, reference=second.public_reference, approve=True
    )
    payout.refresh_from_db()
    assert payout.active_instruction_version_id == method.current_version_id
    assert payout.instruction_amendments.get().reason_code == UNAPPROVED_CORRECTION_REASON
    if gate == "hold":
        assert payout.status == "blocked"
        assert payout.block_reason == "payout_setup_required"
    elif gate == "dispute":
        assert payout.status == "frozen"
    else:
        assert payout.status == "not_eligible"
        assert payout_status(payout)["display_state"] == "awaiting_delivery"


@pytest.mark.parametrize("party", ["traveler", "sender"])
def test_party_to_delivery_cannot_approve_or_reconcile_replacement(party):
    scenario, payout, method, first = _funded_unapproved_dzd(f"b1-own-{party}")
    review_profile(
        actor=scenario.admin,
        reference=first.public_reference,
        decision="needs_attention",
    )
    method, second = _submit_dzd_revision(scenario, method)
    own = getattr(scenario, party)
    own.is_staff = True
    own.save(update_fields=["is_staff"])
    assign_admin_roles(own, ["finance"])
    own = type(own).objects.get(pk=own.pk)

    with pytest.raises(PermissionDenied):
        review_profile(actor=own, reference=second.public_reference, approve=True)
    assert not PayoutProfileReview.objects.filter(profile=second).exists()
    with pytest.raises(PermissionDenied):
        complete_initial_dzd_setup(payout_id=payout.pk, actor=own)
    assert not payout.instruction_amendments.exists()
    assert payout.active_instruction_version_id == payout.method_version_id


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("race", ["double_approve", "submit_vs_approve", "prepare_vs_approve"])
def test_parallel_unapproved_replacement_races(race):
    if connection.vendor != "postgresql":
        pytest.skip("PostgreSQL row-lock race")
    from threading import Barrier

    from .test_phase8fh3_concurrency import _seed_admin_roles, _seed_settings

    _seed_settings()
    _seed_admin_roles()
    scenario, payout, method, first = _funded_unapproved_dzd(f"b1-race-{race}")
    review_profile(
        actor=scenario.admin,
        reference=first.public_reference,
        decision="needs_attention",
    )
    method, second = _submit_dzd_revision(scenario, method, ccp="2222222222", key="22")
    second_version_id = method.current_version_id
    state_version = payout.state_version
    barrier = Barrier(2)

    if race == "submit_vs_approve":
        third_proof = upload_evidence(actor=scenario.traveler, upload=image_upload())

    def run(index):
        connections.close_all()
        try:
            barrier.wait(timeout=15)
            if race == "double_approve" or index == 0:
                review_profile(
                    actor=scenario.admin,
                    reference=second.public_reference,
                    approve=True,
                )
                return "approved"
            if race == "submit_vs_approve":
                submit_dzd_profile(
                    actor=scenario.traveler,
                    expected_revision=method.revision,
                    first_name="QA",
                    last_name="Synthetic",
                    ccp_number="3333333333",
                    ccp_key="33",
                    rip=ccp_rip("3333333333", "33"),
                    proof_reference=third_proof.public_reference,
                )
                return "submitted"
            prepare(
                actor=scenario.admin,
                payout_id=payout.pk,
                expected_state_version=state_version,
            )
            return "prepared"
        except ValidationError as exc:
            return exc.code or "validation_error"
        finally:
            connections.close_all()

    with ThreadPoolExecutor(max_workers=2) as workers:
        results = list(workers.map(run, range(2)))

    payout.refresh_from_db()
    if race == "double_approve":
        assert results == ["approved", "approved"]
        assert second.reviews.count() == 1
        assert payout.instruction_amendments.count() == 1
        assert payout.active_instruction_version_id == second_version_id
        assert payout.status == "eligible"
    elif race == "submit_vs_approve":
        assert results[1] == "submitted"
        if results[0] == "profile_revision_superseded":
            assert not second.reviews.exists()
            assert not payout.instruction_amendments.exists()
            assert payout.active_instruction_version_id == payout.method_version_id
            assert payout.status == "blocked"
        else:
            assert results[0] == "approved"
            # If the approval won before submission, the payout either moved to
            # approved rev2 or stayed on rev1 because rev3 replaced rev2 before
            # release_after_profile_approval checked current_version.
            assert payout.instruction_amendments.count() in (0, 1)
            if payout.instruction_amendments.exists():
                assert payout.active_instruction_version_id == second_version_id
                assert payout.status == "eligible"
            else:
                assert payout.active_instruction_version_id == payout.method_version_id
                assert payout.status == "blocked"
    else:
        assert results[0] == "approved"
        assert results[1] != "prepared"
        assert payout.instruction_amendments.count() == 1
        assert payout.active_instruction_version_id == second_version_id
        assert payout.status == "eligible"
        assert not payout.attempts.exists()
