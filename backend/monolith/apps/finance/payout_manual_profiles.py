"""Finance-only review and explicit sensitive profile access."""

from django.core.exceptions import ValidationError
from django.db import transaction
from django.db.models import Q
from django.utils import timezone
from django.views.decorators.debug import sensitive_variables

from apps.admin_panel.permissions import refuse_own_subject
from apps.admin_panel.services import record_admin_action
from .payout_evidence_retention import require_available_evidence
from .models import (
    DzdPayoutProfileRevision,
    Payout,
    PayoutEvidence,
    PayoutProfileReview,
    PayoutIdentityAttestation,
    TravelerPayoutMethod,
)
from .payout_profiles import require_capabilities, profile_name_consistency
from .sensitive_data import decrypt


def approved_profile(profile, *, funded_payout=None):
    """Current approval, with a narrow supersession exception for funded history.

    Only the original, still-bound instruction can use approval predating funding.
    Revocation, adverse review, invalid evidence and KYC remain live safety gates.
    """
    if (
        not profile
        or not profile.evidence_id
        or profile.evidence.upload_state != "complete"
        or profile.evidence.purpose != "account_document"
        or profile.evidence.owner_id != profile.method.traveler_id
    ):
        return False
    reviews = list(profile.reviews.all())
    review = max(reviews, key=lambda row: row.pk, default=None)
    if not review or review.status != "approved":
        return False
    identity = review.identity_attestation
    if not _valid_identity(identity, profile.method.traveler_id):
        return False
    if not list(identity.successors.all()):
        return True
    bound_at = None
    if (
        funded_payout is not None
        and funded_payout.snapshot_version
        and funded_payout.snapshot_at
        and funded_payout.method == "manual"
        and funded_payout.payout_currency in ("DZD", "EUR")
        and funded_payout.payout_currency == profile.currency
        and funded_payout.method_version_id
        and funded_payout.active_instruction_version_id == funded_payout.method_version_id
        and funded_payout.dzd_profile_revision_id == profile.pk
        and funded_payout.active_instruction_version.dzd_profile_revision_id == profile.pk
        and funded_payout.active_instruction_version.method_id == profile.method_id
        and funded_payout.traveler_id == profile.method.traveler_id
    ):
        historical = max(
            (row for row in reviews if row.created_at <= funded_payout.snapshot_at),
            key=lambda row: row.pk, default=None,
        )
        if historical and historical.status == "approved":
            review = historical
            identity = review.identity_attestation
            if identity.attested_at <= review.created_at:
                bound_at = funded_payout.snapshot_at
    superseded = any(
        bound_at is None or successor.attested_at <= bound_at
        for successor in identity.successors.all()
    )
    return (
        _valid_identity(identity, profile.method.traveler_id)
        and not superseded
    )


def _valid_identity(identity, traveler_id):
    """Supersession is distinct from these non-waivable safety gates."""
    return (
        identity.traveler_id == traveler_id
        and not hasattr(identity, "revocation")
        and identity.kyc_submission.status == "approved"
        and (
            not identity.kyc_submission.expires_at
            or identity.kyc_submission.expires_at > timezone.now()
        )
    )


#: The three outcomes a reviewer can record, and the safe reason code each one
#: leaves on the method. These are the *existing* `PayoutProfileReview` statuses
#: — H4 already reached all three — so naming them here makes the middle one
#: deliberately reachable rather than only arriving as a downgraded approval.
#: There is no second state machine: `approved_profile` still asks the same
#: question of the same latest review row.
REVIEW_DECISIONS = {
    "approved": "",
    "needs_attention": "profile_correction_required",
    "rejected": "profile_rejected",
}


def _require_document(profile):
    evidence = PayoutEvidence.objects.select_for_update(no_key=True).filter(
        pk=profile.evidence_id, upload_state="complete"
    ).first()
    if not evidence:
        raise ValidationError(
            "Full bank document evidence required."
            if profile.currency == "EUR"
            else "Full crossed cheque evidence required."
        )
    require_available_evidence(evidence)


@transaction.atomic
def _record_profile_review(
    *, actor, reference, approve=None, accept_name_difference=False, decision=None
):
    """Record one reviewer decision against one immutable profile revision.

    `decision` is the explicit form and takes precedence: `approved`,
    `needs_attention` (the Traveler is asked to correct and resubmit) or
    `rejected`. `approve=True/False` is retained for the H4 API and maps onto
    `approved`/`rejected` unchanged, so no existing caller changes behaviour.

    Approving a profile whose account-holder name does not match the attested
    identity still requires `accept_name_difference`; without it the decision is
    recorded as `needs_attention` exactly as before.
    """

    require_capabilities(
        actor, "review_payout_profiles", "view_payout_sensitive", "view_payout_evidence"
    )
    if decision is None:
        if approve is None:
            raise ValidationError("A review decision is required.")
        decision = "approved" if approve else "rejected"
    if decision not in REVIEW_DECISIONS:
        raise ValidationError("Unknown payout profile review decision.")
    profile = DzdPayoutProfileRevision.objects.get(public_reference=reference)
    method = TravelerPayoutMethod.objects.select_for_update(no_key=True).get(
        pk=profile.method_id
    )
    from .payout_setup_reconciliation import setup_required_payouts

    sender_id = (
        Payout.objects.filter(
            Q(active_instruction_version__dzd_profile_revision=profile)
            | Q(
                pk__in=setup_required_payouts()
                .filter(
                    traveler_id=method.traveler_id,
                    payout_currency=profile.currency,
                    active_instruction_version__method_id=method.pk,
                )
                .values("pk")
            ),
            traveler_id=method.traveler_id,
            method=Payout.Method.MANUAL,
            payout_currency=profile.currency,
            deal__sender_id=actor.pk,
        )
        .values_list("deal__sender_id", flat=True)
        .first()
    )
    refuse_own_subject(actor.pk, method.traveler_id, sender_id)
    if decision == "approved" and (
        not method.current_version_id
        or method.current_version.dzd_profile_revision_id != profile.pk
    ):
        raise ValidationError(
            "This submission has been replaced by a newer profile revision.",
            code="profile_revision_superseded",
        )
    _require_document(profile)
    result = profile_name_consistency(actor=actor, profile=profile)
    identity = (
        PayoutIdentityAttestation.objects.filter(
            traveler_id=method.traveler_id,
            revocation__isnull=True,
            successors__isnull=True,
            kyc_submission__status="approved",
        )
        .order_by("-pk")
        .first()
    )
    if not identity or (
        identity.kyc_submission.expires_at
        and identity.kyc_submission.expires_at <= timezone.now()
    ):
        raise ValidationError("Current attested identity required.")
    status = decision
    if (
        status == "approved"
        and result["classification"] != "consistent"
        and not accept_name_difference
    ):
        status = "needs_attention"
    latest = profile.reviews.order_by("-pk").first()
    if (
        status == "approved"
        and latest
        and latest.status == status
        and latest.identity_attestation_id == identity.pk
        and latest.reason_code == result["classification"]
    ):
        return latest
    review = PayoutProfileReview.objects.create(
        profile=profile,
        reviewer=actor,
        identity_attestation=identity,
        status=status,
        reason_code=result["classification"],
    )
    if method.current_version.dzd_profile_revision_id == profile.pk:
        previous_status = method.status
        method.status = "ready" if status == "approved" else "needs_review"
        # A refused profile says *which* refusal it was, so the Traveler's card
        # can tell "send us a corrected cheque" apart from "this account was
        # refused". Neither code carries a reviewer's note.
        method.status_reason = REVIEW_DECISIONS[status]
        method.save(update_fields=["status", "status_reason"])
        if previous_status != method.status:
            from .payout_reconciliation import notify_profile_state

            notify_profile_state(method, state="ready" if status == "approved" else "needs_attention",
                                 key=f"{profile.currency.lower()}:{profile.public_reference}:{review.pk}")
    record_admin_action(
        actor=actor,
        action="payout_profile.reviewed",
        target=profile,
        after={
            "review": review.pk,
            "status": status,
            "name_difference_accepted": accept_name_difference,
        },
    )
    return review


def review_profile(
    *, actor, reference, approve=None, accept_name_difference=False, decision=None
):
    """Commit the review before acquiring any Deal/Payout reconciliation lock."""
    review = _record_profile_review(
        actor=actor,
        reference=reference,
        approve=approve,
        accept_name_difference=accept_name_difference,
        decision=decision,
    )
    if review.status == "approved":
        from .payout_setup_reconciliation import release_after_profile_approval

        release_after_profile_approval(profile=review.profile, actor=actor)
    return review


@sensitive_variables()
@transaction.atomic
def reveal_profile(*, actor, reference, reason=""):
    require_capabilities(actor, "view_payout_sensitive", "view_payouts")
    profile = DzdPayoutProfileRevision.objects.select_related("method").get(public_reference=reference)
    refuse_own_subject(actor.pk, profile.method.traveler_id)
    # Only a retained payout can authorize access independently of the photo.
    payouts = Payout.objects.filter(
        Q(active_instruction_version__dzd_profile_revision=profile)
        | Q(dzd_profile_revision=profile)
        | Q(method_version__dzd_profile_revision=profile)
        | Q(attempts__instruction_version__dzd_profile_revision=profile),
        traveler_id=profile.method.traveler_id, method=Payout.Method.MANUAL,
        payout_currency=profile.currency,
    )
    sender = payouts.filter(deal__sender_id=actor.pk).values_list("deal__sender_id", flat=True).first()
    refuse_own_subject(actor.pk, sender)
    reason = reason.strip()
    if payouts.filter(status=Payout.Status.PAID).exists():
        if not reason or len(reason) > 500:
            raise ValidationError("Give a reason to view a settled payout’s bank details.")
    elif profile.evidence_id:
        _require_document(profile)
    values = {}
    if profile.currency == "EUR":
        for field in ("first_name", "last_name", "iban", "bic", "bank_name"):
            values[field] = decrypt(
                getattr(profile, field + "_encrypted"),
                model="DzdPayoutProfileRevision",
                record=profile.public_reference,
                field=field,
            )
        values["bank_country"] = profile.bank_country
    else:
        for field in ("first_name", "last_name", "ccp_number", "ccp_key", "rip"):
            context = dict(
                model="DzdPayoutProfileRevision",
                record=profile.public_reference,
                field=field,
            )
            try:
                values[field] = decrypt(getattr(profile, field + "_encrypted"), **context)
            except ValidationError:
                if field != "rip":
                    raise
                # H1 historical envelopes retain their authenticated field label.
                # New writes always use RIP; neither path accepts unauthenticated data.
                values[field] = decrypt(
                    profile.rip_encrypted, **{**context, "field": "nip"}
                )
    record_admin_action(
        actor=actor, action="payout_profile.revealed", target=profile, reason=reason,
        before={"revealed": False}, after={"revealed": True},
    )
    return values
