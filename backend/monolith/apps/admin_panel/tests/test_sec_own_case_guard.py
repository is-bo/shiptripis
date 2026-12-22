"""S6: staff never decide a case about their own account.

Every reviewing service refuses when the actor is a subject of the case, before
anything is written; a different staff member still decides the same case.
"""

from __future__ import annotations

from uuid import uuid4

import pytest

from django.core.exceptions import PermissionDenied

from apps.accounts.models import User
from apps.admin_panel.console_payout_reviews import confirm_identity
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import (
    AdminRole,
    assign_admin_roles,
    refuse_own_subject,
)
from apps.admin_panel.services import review_flight_proof, review_kyc_submission
from apps.admin_panel.verification_inbox import APPROVED
from apps.deals.cancellation import record_no_show
from apps.deals.models import Deal, DealEvent
from apps.deals.tests.phase4_factories import delivered_scenario, fund_scenario
from apps.disputes.models import Dispute, DisputeEvent
from apps.disputes.services import open_dispute, resolve_dispute, set_dispute_status
from apps.finance.models import PayoutProfileReview
from apps.finance.payout_manual_profiles import review_profile
from apps.finance.tests.factories import build_scenario, make_user
from apps.finance.tests.test_phase8fh4_manual import configured_h4  # noqa: F401
from apps.finance.tests.test_phase_j12_finance_route_performance import build_profile
from apps.kyc.models import KycSubmission
from apps.trips.models import JourneyLegProof
from apps.trips.services import (
    pause_journey,
    pause_own_journey,
    resume_journey,
    resume_own_journey,
)

pytestmark = pytest.mark.usefixtures("simulated_stripe")


def make_staff(email: str, role: str) -> User:
    user = make_user(email, is_staff=True)
    assign_admin_roles(user, (role,))
    return user


def assign_admin_roles_after_staff(user: User, role: str) -> None:
    """Give an existing account (a deal party) the staff role that decides."""
    user.is_staff = True
    user.save(update_fields=["is_staff"])
    assign_admin_roles(user, (role,))


def pending_kyc(user: User) -> KycSubmission:
    return KycSubmission.objects.create(
        user=user,
        document_type=KycSubmission.DocumentType.PASSPORT,
        idempotency_key=uuid4().hex,
        front_image_key="kyc/s6/front.jpg",
        status=KycSubmission.Status.PENDING,
    )


def test_refuse_own_subject_refuses_only_the_actor():
    refuse_own_subject(1, None, 2)
    with pytest.raises(PermissionDenied) as caught:
        refuse_own_subject(2, None, 2)
    assert "own account" in str(caught.value)


@pytest.mark.django_db
def test_own_kyc_submission_is_refused_and_another_trust_staff_decides():
    reviewer = make_staff("s6-kyc-own@example.test", AdminRole.TRUST)
    submission = pending_kyc(reviewer)

    with pytest.raises(PermissionDenied):
        review_kyc_submission(
            actor=reviewer, submission_id=submission.pk, decision=APPROVED
        )
    submission.refresh_from_db()
    assert submission.status == KycSubmission.Status.PENDING
    assert not AdminAuditLog.objects.filter(action__startswith="kyc.").exists()

    other = make_staff("s6-kyc-other@example.test", AdminRole.TRUST)
    review_kyc_submission(actor=other, submission_id=submission.pk, decision=APPROVED)
    submission.refresh_from_db()
    assert submission.status == KycSubmission.Status.APPROVED


@pytest.mark.django_db
def test_own_ticket_proof_is_refused():
    scenario = build_scenario(prefix="s6-proof")
    traveler = scenario.traveler
    assign_admin_roles_after_staff(traveler, AdminRole.TRUST)
    proof = JourneyLegProof.objects.create(
        leg=scenario.leg,
        bucket="test",
        object_key=f"proofs/{uuid4().hex}",
        status=JourneyLegProof.Status.PENDING,
    )

    with pytest.raises(PermissionDenied):
        review_flight_proof(actor=traveler, proof_id=proof.pk, expected_leg_revision=proof.leg.updated_at, decision=APPROVED)
    proof.refresh_from_db()
    assert proof.status == JourneyLegProof.Status.PENDING
    assert not AdminAuditLog.objects.filter(
        action__startswith="flight_proof."
    ).exists()


def _dispute_on_a_delivered_deal(client, prefix: str) -> tuple:
    scenario = delivered_scenario(client, prefix=prefix)
    dispute = open_dispute(
        deal_id=scenario.deal.pk,
        actor_id=scenario.sender.pk,
        category=Dispute.Category.OTHER,
        reason_text="The parcel never arrived.",
    )
    return scenario, dispute


@pytest.mark.django_db
def test_own_dispute_resolution_is_refused_and_another_staff_member_decides(client):
    scenario, dispute = _dispute_on_a_delivered_deal(client, "s6-resolve")
    sender = scenario.sender
    assign_admin_roles_after_staff(sender, AdminRole.FINANCE)

    with pytest.raises(PermissionDenied):
        resolve_dispute(
            dispute_id=dispute.pk,
            admin_actor_id=sender.pk,
            resolution=Dispute.Resolution.FULL_SENDER_REFUND,
        )
    dispute.refresh_from_db()
    assert dispute.status == Dispute.Status.OPEN
    assert not DisputeEvent.objects.filter(
        dispute=dispute, kind=DisputeEvent.Kind.RESOLVED
    ).exists()

    other = scenario.base.admin
    assign_admin_roles_after_staff(other, AdminRole.FINANCE)
    resolve_dispute(
        dispute_id=dispute.pk,
        admin_actor_id=other.pk,
        resolution=Dispute.Resolution.FULL_SENDER_REFUND,
    )
    dispute.refresh_from_db()
    assert dispute.status == Dispute.Status.RESOLVED


@pytest.mark.django_db
def test_own_dispute_status_change_is_refused(client):
    scenario, dispute = _dispute_on_a_delivered_deal(client, "s6-status")
    sender = scenario.sender
    assign_admin_roles_after_staff(sender, AdminRole.FINANCE)

    with pytest.raises(PermissionDenied):
        set_dispute_status(
            dispute_id=dispute.pk,
            status=Dispute.Status.UNDER_REVIEW,
            admin_actor_id=sender.pk,
        )
    dispute.refresh_from_db()
    assert dispute.status == Dispute.Status.OPEN
    assert not DisputeEvent.objects.filter(
        dispute=dispute, kind=DisputeEvent.Kind.STATUS_CHANGED
    ).exists()


@pytest.mark.django_db
def test_own_no_show_is_refused(client):
    scenario = fund_scenario(client, prefix="s6-noshow")
    sender = scenario.sender
    assign_admin_roles_after_staff(sender, AdminRole.TRUST)
    deal_id = scenario.deal.pk

    with pytest.raises(PermissionDenied):
        record_no_show(
            deal_id=deal_id,
            party=Deal.NoShowParty.TRAVELER,
            admin_actor_id=sender.pk,
        )
    deal = Deal.objects.get(pk=deal_id)
    assert not deal.no_show_party
    assert not DealEvent.objects.filter(
        deal_id=deal_id, kind=DealEvent.Kind.NO_SHOW_RECORDED
    ).exists()


@pytest.mark.django_db
def test_own_payout_profile_review_is_refused(configured_h4):  # noqa: F811
    scenario, profile = build_profile("s6-profile", attested=False)
    traveler = scenario.traveler
    assign_admin_roles_after_staff(traveler, AdminRole.FINANCE)

    with pytest.raises(PermissionDenied):
        review_profile(
            actor=traveler,
            reference=profile.public_reference,
            decision="approved",
        )
    assert not PayoutProfileReview.objects.filter(profile=profile).exists()


@pytest.mark.django_db
def test_own_identity_attestation_is_refused():
    staff = make_staff("s6-identity@example.test", AdminRole.TRUST)

    with pytest.raises(PermissionDenied):
        confirm_identity(
            actor=staff,
            traveler_id=staff.pk,
            given_name="Own",
            family_name="Staff",
        )
    from apps.finance.payout_models import PayoutIdentityReviewAssignment

    assert not PayoutIdentityReviewAssignment.objects.filter(
        traveler_id=staff.pk
    ).exists()


@pytest.mark.django_db
def test_own_journey_pause_and_resume_are_refused_and_other_staff_decides():
    from apps.admin_helper.actions import Refused, _journey_check

    scenario = build_scenario(prefix="s6-journey")
    journey = scenario.leg.journey
    traveler = scenario.traveler
    assign_admin_roles_after_staff(traveler, AdminRole.OPS)

    with pytest.raises(PermissionDenied):
        pause_journey(actor=traveler, journey_id=journey.pk, reason="Self pause")
    with pytest.raises(Refused):
        _journey_check(True)(traveler, journey, {}, "Self pause")
    journey.refresh_from_db()
    assert journey.paused_at is None
    assert not AdminAuditLog.objects.filter(action__startswith="journey.").exists()

    # The member path still works for the owner of the trip.
    pause_own_journey(journey=journey, actor=traveler)
    journey.refresh_from_db()
    assert journey.paused_at is not None and not journey.paused_by_staff
    resume_own_journey(journey=journey, actor=traveler)
    journey.refresh_from_db()
    assert journey.paused_at is None

    other = make_staff("s6-journey-other@example.test", AdminRole.OPS)
    pause_journey(actor=other, journey_id=journey.pk, reason="Safety review")
    journey.refresh_from_db()
    assert journey.paused_by_staff is True

    with pytest.raises(PermissionDenied):
        resume_journey(actor=traveler, journey_id=journey.pk, reason="Self resume")
    with pytest.raises(Refused):
        _journey_check(False)(traveler, journey, {}, "Self resume")
    journey.refresh_from_db()
    assert journey.paused_by_staff is True

    resume_journey(actor=other, journey_id=journey.pk, reason="Cleared")
    journey.refresh_from_db()
    assert journey.paused_at is None
