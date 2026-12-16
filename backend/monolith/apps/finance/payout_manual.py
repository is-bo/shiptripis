"""Operator-attested manual settlement (DZD and EUR). Never calls a provider."""

import hashlib
import json

from django.conf import settings
from django.core.exceptions import PermissionDenied, ValidationError
from django.db import transaction
from django.utils import timezone

from apps.admin_panel.services import record_admin_action
from .payout_evidence_retention import require_available_evidence
from .models import PayoutAttempt, PayoutEvidence, PayoutEvent, PayoutFundingAllocation
from .payout_domain import (
    active_holds,
    append_event_locked,
    require_uncommitted,
    source_available_cents,
)
from .payout_execution import (
    PayoutExecutionError,
    _lock_payout_aggregate,
    assert_release_gate,
)
from .payout_profiles import require_capabilities
from .payout_reconciliation import notify_payout_state
from .payout_snapshots import SETTLEMENT_CURRENCY, payout_source_matches
from .money import convert_eur_cents
from .payout_setup_reconciliation import SETTLEMENT_BASES


def authorize(actor):
    require_capabilities(
        actor,
        "view_payouts",
        "retry_payouts",
        "view_payout_sensitive",
        "view_payout_evidence",
    )


def _require_rail_enabled(payout):
    if payout.payout_currency == "DZD" and not settings.PAYOUT_DZD_EXECUTION_ENABLED:
        raise PermissionDenied("Manual DZD execution is disabled.")


def _release_gate_message(code: str, *, settlement_award: bool) -> str:
    """The refusal text this rail has always shown for each gate code."""

    if code == "scheduled_arrival_floor_open":
        return "The funded arrival floor is still open."
    if code == "settlement_award_missing":
        return "Reviewed settlement award required."
    if code in ("finance_hold_active", "dispute_active"):
        return "A dispute or hold prevents progression."
    if settlement_award:
        return "Protection period is still open."
    return "Delivery and protection gate prevents progression."


def _gate(payout, balance, sources):
    from config.settings.payments import payment_mode
    from .mode_safety import require_object_mode
    from .payout_manual_profiles import approved_profile
    from .models import TravelerPayoutMethod

    require_object_mode(payout.provider_mode)
    currency = payout.payout_currency
    if (
        not payout.snapshot_version
        or payout.method != "manual"
        or currency not in ("DZD", "EUR")
        or payout.provider_mode != payment_mode(settings)
    ):
        raise ValidationError("A versioned manual payout in this payment environment is required.")
    if payout.block_reason or payout.amount_eur_cents <= 0 or not payout.eligible_at:
        raise ValidationError("Payout is not eligible.")
    if payout.status not in ("eligible", "scheduled", "processing", "sent"):
        raise ValidationError("Payout state prevents progression.")
    settlement_award = payout.eligibility_basis in SETTLEMENT_BASES
    try:
        assert_release_gate(payout)
    except PayoutExecutionError as exc:
        raise ValidationError(
            _release_gate_message(exc.code, settlement_award=settlement_award)
        )
    deal = payout.deal
    if not settlement_award and (balance.outstanding_eur_cents or balance.refunded_eur_cents):
        raise ValidationError("Funding is not settled.")
    funding = tuple(source for source in sources if source.status == "succeeded" and not source.is_unapplied)
    # A posting deposit captured in another currency can pay only the platform
    # fee; it is fee money, never this payout's source, so it alone is exempt
    # from the source check, and only while its credit stays inside that fee.
    terms = getattr(deal, "terms", None)
    fee_ids = {
        source.pk
        for source in funding
        if source.order_id == balance.credit_source_id
        and SETTLEMENT_CURRENCY.get(source.provider) != payout.payout_currency
        and balance.credited_eur_cents
        <= (int(terms.platform_total_minor) if terms else 0)
    }
    if currency == "DZD":
        if not payout.fx_rate_micros or payout.payout_amount_minor != convert_eur_cents(
            payout.amount_eur_cents, to_currency="DZD", rate_micros=payout.fx_rate_micros
        ):
            raise ValidationError("Frozen settlement amount is inconsistent.")
        fx = next((source for source in funding if source.pk == payout.fx_source_attempt_id), None)
        if (
            fx is None
            or fx.fx_settings_version_id != payout.fx_settings_version_id
            or fx.fx_source != payout.fx_source
            or fx.fx_snapshot_at != payout.fx_snapshot_at
            or any(
                not payout_source_matches(payout, source)
                for source in funding
                if source.pk not in fee_ids
            )
        ):
            raise ValidationError("Frozen Chargily funding provenance is inconsistent.")
    else:
        if (
            payout.fx_rate_micros is not None
            or payout.fx_settings_version_id is not None
            or payout.fx_snapshot_at is not None
            or payout.fx_source_attempt_id is not None
            or payout.fx_source != ""
            or payout.rounding_policy != ""
            or payout.payout_amount_exponent != 2
            or payout.payout_amount_minor != payout.amount_eur_cents
        ):
            raise ValidationError("Frozen settlement amount is inconsistent.")
        if any(
            not payout_source_matches(payout, source)
            for source in funding
            if source.pk not in fee_ids
        ):
            raise ValidationError("Frozen Stripe funding provenance is inconsistent.")
    version = payout.active_instruction_version
    if (
        not version
        or version.rail != "manual"
        or version.currency != currency
        or version.method.traveler_id != payout.traveler_id
        or (
            version.dzd_profile_revision_id
            and version.dzd_profile_revision.currency != currency
        )
    ):
        raise ValidationError("Frozen destination is invalid.")
    TravelerPayoutMethod.objects.select_for_update(no_key=True).get(
        pk=version.method_id
    )
    if not approved_profile(version.dzd_profile_revision, funded_payout=payout):
        raise ValidationError(
            "Reviewed profile and bank document are required."
            if currency == "EUR"
            else "Reviewed profile and crossed cheque are required."
        )


def _identity(payout):
    return hashlib.sha256(
        json.dumps(
            [
                str(payout.public_reference),
                payout.amount_eur_cents,
                payout.payout_amount_minor,
                payout.fx_rate_micros,
                payout.active_instruction_version_id,
                payout.provider_mode,
            ]
        ).encode()
    ).hexdigest()


def _event(payout, *, actor, reason, previous=None, evidence=None, ledger_id=None):
    previous = previous or payout.status
    if evidence:
        payout.state_version += 1
        payout.save(update_fields=["state_version"])
        event = PayoutEvent.objects.create(
            payout=payout,
            sequence=payout.state_version,
            previous_state=previous,
            new_state=payout.status,
            reason_code=reason,
            actor=actor,
            evidence=evidence,
            ledger_transaction_id=ledger_id,
        )
    else:
        event = append_event_locked(
            payout,
            previous=previous,
            reason=reason,
            actor=actor,
            ledger_transaction_id=ledger_id,
        )
    record_admin_action(
        actor=actor,
        action=f"payout.{reason}",
        target=payout,
        after={"event": str(event.event_uuid)},
    )
    return event


def _attempt(payout, actor, sequence):
    attempt = payout.attempts.select_for_update(no_key=True).get(
        sequence=sequence, rail="manual"
    )
    if attempt.operator_id != actor.pk:
        raise PermissionDenied(
            "Only the claiming operator may execute this instruction."
        )
    if attempt.request_fingerprint != _identity(payout):
        raise ValidationError("Instruction identity changed.")
    return attempt


@transaction.atomic
def prepare(*, actor, payout_id, expected_state_version):
    authorize(actor)
    payout, balance, sources = _lock_payout_aggregate(payout_id)
    _require_rail_enabled(payout)
    _gate(payout, balance, sources)
    if payout.state_version != expected_state_version or payout.status != "eligible":
        raise ValidationError("Instruction revision conflict.")
    require_uncommitted(payout)
    if payout.attempts.filter(status="prepared").exists():
        raise ValidationError("An operator already owns this instruction.")
    attempt = PayoutAttempt.objects.create(
        payout=payout,
        sequence=payout.attempts.count() + 1,
        instruction_version=payout.active_instruction_version,
        amount_revision=payout.amount_revisions.order_by("-revision").first(),
        amount_eur_cents=payout.amount_eur_cents,
        currency=payout.payout_currency,
        rail="manual",
        provider_mode=payout.provider_mode,
        operator=actor,
        idempotency_key=f"manual:{payout.public_reference}:{payout.state_version}",
        request_fingerprint=_identity(payout),
    )
    needed = payout.amount_eur_cents
    credited = balance.credited_eur_cents
    for source in sources:
        if not payout_source_matches(payout, source):
            continue
        available = source_available_cents(source)
        if source.order_id == balance.credit_source_id:
            available = min(available, credited)
        take = min(available, needed)
        if take <= 0:
            continue
        PayoutFundingAllocation.objects.create(
            payout=payout,
            attempt=attempt,
            source_attempt=source,
            allocation_key=f"manual:{attempt.pk}:{source.pk}",
            source_charge_id=source.provider_charge_id,
            provider=source.provider,
            provider_mode=source.provider_mode,
            purpose=source.order.purpose,
            currency=source.payment_currency,
            amount_eur_cents=take,
        )
        needed -= take
        if source.order_id == balance.credit_source_id:
            credited -= take
    if needed:
        raise ValidationError("Available funding does not cover this instruction.")
    if active_holds(payout).exists():
        raise ValidationError("A funding source hold prevents preparation.")
    payout.status = "scheduled"
    payout.scheduled_for = timezone.now()
    payout.save(update_fields=["status", "scheduled_for"])
    _event(
        payout, actor=actor, reason="manual_instruction_created", previous="eligible"
    )
    return payout


def _check_allocations(payout, attempt, balance, sources):
    valid = {source.pk: source for source in sources if payout_source_matches(payout, source)}
    total = credited = 0
    allocations = PayoutFundingAllocation.objects.filter(
        payout=payout, attempt=attempt, release__isnull=True,
    )
    for allocation in allocations:
        source = valid.get(allocation.source_attempt_id)
        if (
            source is None or allocation.provider != source.provider
            or allocation.provider_mode != source.provider_mode
            or allocation.currency != source.payment_currency
        ):
            raise ValidationError("Prepared funding no longer matches this instruction.")
        total += allocation.amount_eur_cents
        if source.order_id == balance.credit_source_id:
            credited += allocation.amount_eur_cents
    if total != payout.amount_eur_cents or credited > balance.credited_eur_cents:
        raise ValidationError("Prepared funding does not cover this instruction.")


@transaction.atomic
def begin(*, actor, payout_id, sequence):
    authorize(actor)
    payout, balance, sources = _lock_payout_aggregate(payout_id)
    _require_rail_enabled(payout)
    _gate(payout, balance, sources)
    attempt = _attempt(payout, actor, sequence)
    if attempt.status != "prepared" or payout.status != "scheduled":
        raise ValidationError("Instruction is not prepared.")
    _check_allocations(payout, attempt, balance, sources)
    attempt.status, attempt.committed_at = "dispatch_committed", timezone.now()
    attempt.save(update_fields=["status", "committed_at"])
    payout.status = "processing"
    payout.save(update_fields=["status"])
    _event(
        payout, actor=actor, reason="manual_instruction_committed", previous="scheduled"
    )
    notify_payout_state(payout, "processing")
    return payout


@transaction.atomic
def release(*, actor, payout_id, sequence):
    authorize(actor)
    payout, _, _ = _lock_payout_aggregate(payout_id)
    _require_rail_enabled(payout)
    from .mode_safety import require_object_mode

    require_object_mode(payout.provider_mode)
    attempt = _attempt(payout, actor, sequence)
    if attempt.status != "prepared" or attempt.committed_at:
        raise ValidationError("Committed instructions require recovery review.")
    from .models import PayoutFundingRelease

    for allocation in payout.funding_allocations.filter(
        attempt=attempt, release__isnull=True
    ):
        PayoutFundingRelease.objects.create(
            allocation=allocation,
            reason_code="manual_preparation_released",
            actor=actor,
        )
    attempt.status = "cancelled"
    attempt.save(update_fields=["status"])
    previous = payout.status
    if payout.status == "scheduled":
        payout.status = "eligible"
        payout.save(update_fields=["status"])
    _event(payout, actor=actor, reason="manual_preparation_released", previous=previous)
    return payout


@transaction.atomic
def confirm(
    *, actor, payout_id, sequence, evidence_reference, settled=False, confirmed=False
):
    authorize(actor)
    if confirmed is not True or type(settled) is not bool:
        raise ValidationError("Explicit exact-transfer attestation is required.")
    payout, balance, sources = _lock_payout_aggregate(payout_id)
    _require_rail_enabled(payout)
    attempt = _attempt(payout, actor, sequence)
    if payout.status == "paid" and attempt.status == "succeeded":
        if (
            not settled
            or not attempt.manual_receipts.filter(
                evidence__public_reference=evidence_reference, completed_attested=True
            ).exists()
        ):
            raise ValidationError("Settlement replay conflicts with recorded evidence.")
        return payout
    _gate(payout, balance, sources)
    if attempt.status not in ("dispatch_committed", "sent") or not attempt.committed_at:
        raise ValidationError("Transfer has not been committed.")
    _check_allocations(payout, attempt, balance, sources)
    evidence = PayoutEvidence.objects.select_for_update(no_key=True).get(
        public_reference=evidence_reference,
        owner=actor,
        purpose="transfer_receipt",
        upload_state="complete",
    )
    if PayoutEvent.objects.filter(evidence=evidence).exclude(payout=payout).exists():
        raise ValidationError("Receipt belongs to another payout.")
    if not evidence.digest or not evidence.object_key:
        raise ValidationError("Stored transfer receipt is required.")
    from .models import ManualPayoutReceipt

    receipt = ManualPayoutReceipt.objects.filter(evidence=evidence).first()
    if receipt:
        if receipt.attempt_id != attempt.pk or receipt.completed_attested != settled:
            raise ValidationError(
                "Upload new evidence for a changed settlement attestation."
            )
        return payout
    require_available_evidence(evidence)
    ManualPayoutReceipt.objects.create(
        attempt=attempt,
        evidence=evidence,
        revision=attempt.manual_receipts.count() + 1,
        operator=actor,
        completed_attested=settled,
    )
    previous = payout.status
    payout.sent_at = payout.sent_at or timezone.now()
    payout.status = "sent"
    payout.save(update_fields=["status", "sent_at"])
    attempt.status = "sent"
    attempt.save(update_fields=["status"])
    _event(
        payout,
        actor=actor,
        reason="manual_transfer_sent",
        previous=previous,
        evidence=evidence,
    )
    if settled:
        from .ledger import record_payout

        payout.status, payout.paid_at = "paid", timezone.now()
        payout.reference = f"manual:{attempt.pk}:{evidence.public_reference}"
        payout.admin_actor = actor
        payout.save(update_fields=["status", "paid_at", "reference", "admin_actor"])
        attempt.status, attempt.result_at = "succeeded", payout.paid_at
        attempt.save(update_fields=["status", "result_at"])
        posting = record_payout(
            payout_id=payout.pk,
            deal_id=payout.deal_id,
            traveler_id=payout.traveler_id,
            amount_eur_cents=attempt.amount_eur_cents,
        )
        _event(
            payout,
            actor=actor,
            reason="manual_transfer_settled",
            previous="sent",
            evidence=evidence,
            ledger_id=posting.transaction_id,
        )
    notify_payout_state(payout, "paid" if settled else "sent")
    return payout
