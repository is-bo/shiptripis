"""Complete an empty slot or replace a never-approved manual destination."""

from django.db import transaction
from django.db import models
from django.utils import timezone

from apps.admin_panel.permissions import refuse_own_subject
from apps.admin_panel.services import record_admin_action
from apps.core.financial_locks import lock_deal_lifecycle
from apps.disputes.models import Dispute

from .models import (
    Payout,
    PayoutInstructionAmendment,
    PayoutProfileReview,
    StripePayoutAccount,
    TravelerPayoutMethod,
)
from .payout_accounts import evaluate_readiness
from .payout_domain import append_event_locked, require_uncommitted
from .payout_manual_profiles import approved_profile
from .payout_profiles import POLICY_VERSION, require_capabilities


SETTLEMENT_BASES = frozenset({"cancellation_compensation", "dispute_settlement"})
INITIAL_SETUP_REASON = "initial_payout_setup_completed"
UNAPPROVED_CORRECTION_REASON = "unapproved_profile_replaced"
MANUAL_SETUP_REASONS = (INITIAL_SETUP_REASON, UNAPPROVED_CORRECTION_REASON)


def setup_required_payouts():
    """Read-only inventory; the domain command repeats all checks under locks."""
    approved_old = PayoutProfileReview.objects.filter(
        profile_id=models.OuterRef(
            "active_instruction_version__dzd_profile_revision_id"
        ),
        status="approved",
    )
    return (
        Payout.objects.filter(
            snapshot_version__gt=0,
            method="manual",
            payout_currency__in=("DZD", "EUR"),
            block_reason="payout_setup_required",
            status__in=("blocked", "not_eligible"),
            method_version_id__isnull=False,
            active_instruction_version_id__isnull=False,
            active_instruction_version_id=models.F("method_version_id"),
        )
        .filter(
            models.Q(
                dzd_profile_revision_id__isnull=True,
                active_instruction_version__dzd_profile_revision_id__isnull=True,
            )
            | models.Q(
                dzd_profile_revision_id=models.F(
                    "active_instruction_version__dzd_profile_revision_id"
                ),
                active_instruction_version__dzd_profile_revision_id__isnull=False,
            )
        )
        .exclude(models.Exists(approved_old))
        .order_by("pk")
    )


def pending_setup_rechecks():
    """An amendment committed but release evaluation was interrupted."""
    return (
        Payout.objects.filter(
            block_reason="payout_setup_required",
            status__in=("blocked", "not_eligible"),
            instruction_amendments__reason_code__in=MANUAL_SETUP_REASONS,
        )
        .distinct()
        .order_by("pk")
    )


def initial_setup_reason(payout, method):
    """A stable, non-sensitive refusal code for dry runs and locked writes."""
    from .payout_manual_eur import MANUAL_EUR_COUNTRIES

    old = payout.active_instruction_version
    currency = payout.payout_currency
    if (
        payout.snapshot_version < 1
        or payout.provider_mode not in ("test", "live")
        or not payout.funding_attempt_id
        or payout.funding_attempt.provider_mode != payout.provider_mode
        or (currency == "DZD" and not payout.fx_rate_micros)
        or (currency == "EUR" and payout.fx_rate_micros is not None)
        or payout.payout_amount_minor is None
        or payout.method != "manual"
        or currency not in ("DZD", "EUR")
        or payout.block_reason != "payout_setup_required"
        or payout.status not in ("blocked", "not_eligible")
        or not old
        or payout.method_version_id != old.pk
        or payout.dzd_profile_revision_id != old.dzd_profile_revision_id
        or old.rail != "manual"
        or old.currency != currency
        or old.method_id != method.pk
        or method.traveler_id != payout.traveler_id
        or method.currency != currency
        or method.method != "manual"
    ):
        return "not_initial_setup_placeholder"
    old_profile = old.dzd_profile_revision
    if old_profile is not None:
        if old_profile.method_id != method.pk or old_profile.currency != currency:
            return "not_initial_setup_placeholder"
        # Full review history: an approval later withdrawn, rejected or
        # superseded still counts as approved and never qualifies.
        if old_profile.reviews.filter(status="approved").exists():
            return "previous_profile_was_approved"
    if (
        payout.instruction_amendments.exists()
        or payout.instruction_confirmations.exists()
    ):
        return "instruction_change_pending_or_recorded"
    if payout.attempts.exists():
        return "payout_attempt_exists"
    version = method.current_version
    if (
        not method.enabled
        or method.status != "ready"
        or not version
        or version.pk == old.pk
        or version.method_id != method.pk
        or version.sequence <= old.sequence
        or version.rail != "manual"
        or version.currency != currency
        or (
            currency == "DZD"
            and version.country != "DZ"
        )
        or (
            currency == "EUR"
            and version.country not in MANUAL_EUR_COUNTRIES
        )
        or version.policy_version != POLICY_VERSION
        or not version.dzd_profile_revision_id
        or version.dzd_profile_revision.method_id != method.pk
        or version.dzd_profile_revision.currency != currency
        or (
            old_profile is not None
            and (
                version.dzd_profile_revision_id == old_profile.pk
                or version.dzd_profile_revision.sequence <= old_profile.sequence
            )
        )
        or version.created_by_id != payout.traveler_id
        or version.source != "traveler"
        or not payout.snapshot_at
        or old.consent_at > payout.snapshot_at
        or version.consent_at <= payout.snapshot_at
        or version.dzd_profile_revision.submitted_at <= payout.snapshot_at
    ):
        return "no_current_traveler_submitted_profile"
    if not approved_profile(version.dzd_profile_revision):
        return "profile_not_approved_or_identity_invalid"
    return ""


@transaction.atomic
def complete_initial_dzd_setup(*, payout_id, actor):
    """One explicit amendment from an empty slot or never-approved profile.

    The traveler's post-funding profile submission and version consent, plus
    Finance's approval of that revision, authorize moving a manual EUR or DZD
    payout when nothing was sent and its funded profile revision was never
    approved. A destination that was ever approved is never eligible here; it
    still needs confirm_instruction/amend_instruction.
    """
    require_capabilities(actor, "review_payout_profiles", "view_payout_sensitive")
    seed = Payout.objects.get(pk=payout_id)
    from .mode_safety import require_object_mode, require_provider_mode

    require_object_mode(seed.provider_mode)
    require_provider_mode(seed.provider_mode)
    lock_deal_lifecycle(seed.deal_id)
    payout = (
        Payout.objects.select_for_update(of=("self",), no_key=True)
        .select_related("deal")
        .get(pk=payout_id)
    )
    refuse_own_subject(actor.pk, payout.traveler_id, payout.deal.sender_id)
    if payout.instruction_amendments.filter(
        reason_code__in=MANUAL_SETUP_REASONS
    ).exists():
        return "already_reconciled"
    if payout.block_reason != "payout_setup_required":
        return "not_setup_required"
    old = payout.active_instruction_version
    if not old:
        return "not_initial_setup_placeholder"
    method = (
        TravelerPayoutMethod.objects.select_for_update(of=("self",), no_key=True)
        .select_related("current_version__dzd_profile_revision")
        .get(pk=old.method_id)
    )
    reason = initial_setup_reason(payout, method)
    if reason:
        return reason
    require_uncommitted(payout)
    version = method.current_version
    replaced = old.dzd_profile_revision_id is not None
    reason_code = UNAPPROVED_CORRECTION_REASON if replaced else INITIAL_SETUP_REASON
    amendment = PayoutInstructionAmendment.objects.create(
        payout=payout,
        sequence=1,
        old_version=old,
        new_version=version,
        traveler=payout.traveler,
        confirmed_at=version.consent_at,
        reviewed_by=actor,
        reason_code=reason_code,
        expected_state=payout.status,
        expected_state_version=payout.state_version,
    )
    payout.active_instruction_version = version
    payout.save(update_fields=["active_instruction_version"])
    append_event_locked(
        payout,
        previous=payout.status,
        reason=reason_code,
        actor=actor,
    )
    record_admin_action(
        actor=actor,
        action=(
            "payout.unapproved_profile_replaced"
            if replaced
            else "payout.initial_setup_reconciled"
        ),
        target=amendment,
        before=(
            {
                "payout": payout.pk,
                "old_version": old.pk,
                "profile_revision": old.dzd_profile_revision_id,
            }
            if replaced
            else None
        ),
        after={
            "payout": payout.pk,
            "old_version": old.pk,
            "new_version": version.pk,
            "profile_revision": version.dzd_profile_revision_id,
            "source": "traveler_submission_and_admin_approval",
        },
    )
    # Snapshot fields (including the originally funded profile) remain immutable.
    # Readiness is evaluated separately after this transition commits.
    return "reconciled"


def eur_initial_setup_reason(payout, method, account):
    """A stable refusal code for the EUR placeholder transition, or ""."""

    old = payout.active_instruction_version
    if (
        payout.snapshot_version < 1
        or payout.provider_mode not in ("test", "live")
        or payout.method != "stripe_transfer"
        or payout.payout_currency != "EUR"
        or payout.block_reason != "payout_setup_required"
        or payout.status not in ("blocked", "not_eligible", "eligible")
        or not old
        or payout.method_version_id != old.pk
        or old.rail != "stripe_transfer"
        or old.currency != "EUR"
        or old.stripe_account_id is not None
        or old.method_id != method.pk
        or method.traveler_id != payout.traveler_id
        or method.currency != "EUR"
        or method.method != "stripe_connect"
    ):
        return "not_initial_setup_placeholder"
    if (
        payout.instruction_amendments.exists()
        or payout.instruction_confirmations.exists()
    ):
        return "instruction_change_pending_or_recorded"
    if payout.attempts.exists():
        return "payout_attempt_exists"
    version = method.current_version
    if (
        not version
        or version.pk == old.pk
        or version.method_id != method.pk
        or version.sequence <= old.sequence
        or version.rail != "stripe_transfer"
        or version.currency != "EUR"
        or account is None
        or not account.active
        or account.traveler_id != payout.traveler_id
        or account.provider_mode != payout.provider_mode
        or not payout.snapshot_at
        or version.consent_at <= payout.snapshot_at
    ):
        return "no_current_traveler_account"
    if not evaluate_readiness(account).ready:
        return "account_not_ready"
    return ""


@transaction.atomic
def complete_initial_eur_setup(*, payout_id):
    """One amendment from a funded empty EUR slot to the traveler's ready account.

    Stripe's onboarding of the traveler's own connected account is the review
    here, so the traveler is recorded as both the confirming and the reviewing
    party. A real funded destination is never changed by this path.
    """

    seed = Payout.objects.get(pk=payout_id)
    from .mode_safety import require_object_mode, require_provider_mode

    require_object_mode(seed.provider_mode)
    require_provider_mode(seed.provider_mode)
    lock_deal_lifecycle(seed.deal_id)
    payout = Payout.objects.select_for_update(no_key=True).get(pk=payout_id)
    if payout.instruction_amendments.filter(
        reason_code="initial_payout_setup_completed"
    ).exists():
        return "already_reconciled"
    if payout.block_reason != "payout_setup_required":
        return "not_setup_required"
    old = payout.active_instruction_version
    if not old:
        return "not_initial_setup_placeholder"
    method = (
        TravelerPayoutMethod.objects.select_for_update(of=("self",), no_key=True)
        .select_related("current_version__stripe_account")
        .get(pk=old.method_id)
    )
    version = method.current_version
    account = None
    if version and version.stripe_account_id:
        account = StripePayoutAccount.objects.select_for_update(no_key=True).get(
            pk=version.stripe_account_id
        )
    reason = eur_initial_setup_reason(payout, method, account)
    if reason:
        return reason
    require_uncommitted(payout)
    amendment = PayoutInstructionAmendment.objects.create(
        payout=payout,
        sequence=1,
        old_version=old,
        new_version=version,
        traveler=payout.traveler,
        confirmed_at=version.consent_at,
        reviewed_by=payout.traveler,
        reason_code="initial_payout_setup_completed",
        expected_state=payout.status,
        expected_state_version=payout.state_version,
    )
    payout.active_instruction_version = version
    payout.save(update_fields=["active_instruction_version"])
    append_event_locked(
        payout,
        previous=payout.status,
        reason="initial_payout_setup_completed",
        actor=payout.traveler,
    )
    record_admin_action(
        actor=payout.traveler,
        action="payout.initial_setup_reconciled",
        target=amendment,
        after={
            "payout": payout.pk,
            "old_version": old.pk,
            "new_version": version.pk,
            "account": account.pk,
            "source": "provider_readiness_observation",
        },
    )
    return "reconciled"


@transaction.atomic
def reevaluate_settlement_setup(*, payout_id):
    """Re-run the settlement award's readiness, without delivery-only gates."""
    seed = Payout.objects.get(pk=payout_id)
    lock_deal_lifecycle(seed.deal_id)
    payout = (
        Payout.objects.select_for_update(no_key=True)
        .select_related("deal")
        .get(pk=payout_id)
    )
    if payout.eligibility_basis not in SETTLEMENT_BASES:
        return "not_settlement_award"
    if payout.status in (
        "paid",
        "cancelled",
        "processing",
        "sent",
        "scheduled",
        "frozen",
    ):
        return f"payout_{payout.status}"
    if (
        not payout.eligibility_decision_reference
        or not payout.amount_revisions.filter(
            settlement_reference=payout.eligibility_decision_reference,
            amount_eur_cents=payout.amount_eur_cents,
        ).exists()
        or payout.amount_eur_cents <= 0
    ):
        return "settlement_award_missing"
    if payout.block_reason == "payout_setup_required":
        version = payout.active_instruction_version
        if payout.method == "stripe_transfer":
            account = version.stripe_account if version else None
            if account and account.active and evaluate_readiness(account).ready:
                payout.block_reason = ""
                payout.save(update_fields=["block_reason"])
        elif version and approved_profile(
            version.dzd_profile_revision, funded_payout=payout
        ):
            payout.block_reason = ""
            payout.save(update_fields=["block_reason"])
    if payout.block_reason:
        return payout.block_reason
    if payout.deal.disputes.filter(status__in=Dispute.ACTIVE_STATUSES).exists():
        return "dispute_active"
    if payout.deal.delivery_confirmed_at and (
        not payout.deal.protection_ends_at
        or payout.deal.protection_ends_at > timezone.now()
    ):
        return "protection_open"
    if payout.status != "eligible":
        previous = payout.status
        payout.status = "eligible"
        payout.eligible_at = payout.eligible_at or timezone.now()
        payout.save(update_fields=["status", "eligible_at", "updated_at"])
        append_event_locked(payout, previous=previous, reason="settlement_eligibility")
    if payout.method == "stripe_transfer":
        from .payout_release import _arm_execution

        _arm_execution(payout)
    return "eligible"


def release_after_profile_approval(*, profile, actor):
    """Release active-bound payouts and move eligible setup-required slots."""
    from .payout_release import evaluate_payout_release

    bound = Payout.objects.filter(
        active_instruction_version__dzd_profile_revision_id=profile.pk,
        status__in=("blocked", "eligible", "scheduled"),
    ).values_list("pk", "deal_id", "eligibility_basis")
    for payout_id, deal_id, basis in bound.iterator():
        if basis in SETTLEMENT_BASES:
            reevaluate_settlement_setup(payout_id=payout_id)
        else:
            evaluate_payout_release(deal_id=deal_id)
    profile.method.refresh_from_db()
    if profile.method.current_version is None or (
        profile.method.current_version.dzd_profile_revision_id != profile.pk
    ):
        return
    candidates = setup_required_payouts().filter(
        traveler_id=profile.method.traveler_id,
        payout_currency=profile.currency,
        active_instruction_version__method_id=profile.method_id,
    )
    for payout_id, deal_id, basis in candidates.values_list(
        "pk", "deal_id", "eligibility_basis"
    ).iterator():
        if complete_initial_dzd_setup(payout_id=payout_id, actor=actor) != "reconciled":
            continue
        if basis in SETTLEMENT_BASES:
            reevaluate_settlement_setup(payout_id=payout_id)
        else:
            evaluate_payout_release(deal_id=deal_id)
    for payout_id, deal_id, basis in (
        pending_setup_rechecks()
        .filter(
            traveler_id=profile.method.traveler_id,
            active_instruction_version__dzd_profile_revision_id=profile.pk,
        )
        .values_list("pk", "deal_id", "eligibility_basis")
        .iterator()
    ):
        if basis in SETTLEMENT_BASES:
            reevaluate_settlement_setup(payout_id=payout_id)
        else:
            evaluate_payout_release(deal_id=deal_id)


def release_after_account_ready(*, account_id):
    """Release every funded EUR payout that was only waiting for this account.

    The EUR twin of `release_after_profile_approval`. A payout funded against
    the empty placeholder version first takes its initial amendment; every
    candidate then walks the same gate it would have walked at window end, so
    a deal still in carriage is left waiting for delivery and protection.
    """

    from .payout_release import evaluate_payout_release

    traveler_id = StripePayoutAccount.objects.values_list(
        "traveler_id", flat=True
    ).get(pk=account_id)
    candidates = Payout.objects.filter(
        traveler_id=traveler_id,
        snapshot_version__gt=0,
        method="stripe_transfer",
        payout_currency="EUR",
        block_reason="payout_setup_required",
        status__in=("blocked", "not_eligible", "eligible"),
    ).values_list("pk", "deal_id", "eligibility_basis")
    for payout_id, deal_id, basis in candidates.iterator():
        if complete_initial_eur_setup(payout_id=payout_id) not in (
            "reconciled",
            "already_reconciled",
            "not_initial_setup_placeholder",
        ):
            continue
        if basis in SETTLEMENT_BASES:
            reevaluate_settlement_setup(payout_id=payout_id)
        else:
            evaluate_payout_release(deal_id=deal_id)
