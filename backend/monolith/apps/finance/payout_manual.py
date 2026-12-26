"""Operator-attested manual settlement (DZD and EUR). Never calls a provider."""

import hashlib
import json
import uuid

from django.conf import settings
from django.contrib.auth import get_user_model
from django.core.exceptions import PermissionDenied, ValidationError
from django.db import transaction
from django.utils import timezone

from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import has_all_admin_permissions, refuse_own_subject
from apps.admin_panel.services import record_admin_action
from apps.admin_panel.two_step import fresh_until
from .payout_evidence_retention import require_available_evidence
from .models import PayoutAttempt, PayoutEvidence, PayoutEvent, PayoutFundingAllocation
from .payout_domain import (
    active_holds,
    amend_instruction,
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

_CANCEL_EVENT = "manual_transfer_cancelled"
_RETURN_EVENT = "manual_transfer_returned"
_HANDOVER_EVENT = "manual_attempt_handed_over"
_REQUEUE_EVENT = "manual_payout_requeued"
CORRECTED_REASON = "details_corrected_after_return"
_CANCEL_ACTION = f"payout.{_CANCEL_EVENT}"
_RETURN_ACTION = f"payout.{_RETURN_EVENT}"
_HANDOVER_ACTION = f"payout.{_HANDOVER_EVENT}"
_CANCEL_FROM = ("processing", "sent", "paid")
_RETURN_FROM = ("sent", "paid")
_CANCEL_ATTEMPT = {
    "processing": "dispatch_committed",
    "sent": "sent",
    "paid": "succeeded",
}
_HANDOVER_PAYOUT_STATUSES = {
    "prepared": ("scheduled", "frozen"),
    "dispatch_committed": ("processing", "frozen"),
    "sent": ("sent", "frozen"),
}
_ENDED_ATTEMPT_STATUSES = ("cancelled", "returned")

_PREPARE_REASON = "Operator claimed the manual payout instruction."
_BEGIN_REASON = "Operator started the manual bank transfer."
_SENT_REASON = "Operator recorded transfer receipt and attested the transfer was sent."
_SETTLED_REASON = "Operator attested the bank transfer settled and discharged the payout."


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
    if code == "provider_reversal_unresolved":
        return "A provider dispute or refund notice for this payment is still being checked."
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


def _state_snapshot(payout, attempt=None):
    return {
        "status": payout.status,
        "state_version": payout.state_version,
        "attempt_sequence": attempt.sequence if attempt is not None else None,
        "attempt_status": attempt.status if attempt is not None else None,
        "operator_id": attempt.operator_id if attempt is not None else None,
    }


def _validate_reason(reason, message):
    if not isinstance(reason, str):
        raise ValidationError(message)
    reason = reason.strip()
    if not 1 <= len(reason) <= 500:
        raise ValidationError(message)
    return reason


def _parse_uuid(value, *, message):
    if isinstance(value, uuid.UUID):
        return value
    if not isinstance(value, str) or not value.strip():
        raise ValidationError(message)
    try:
        return uuid.UUID(value.strip())
    except (ValueError, AttributeError):
        raise ValidationError(message) from None


def _event(
    payout,
    *,
    actor,
    reason,
    previous=None,
    evidence=None,
    ledger_id=None,
    before=None,
    attempt=None,
    audit_reason="",
):
    previous = previous or payout.status
    event = append_event_locked(
        payout,
        previous=previous,
        reason=reason,
        actor=actor,
        evidence=evidence,
        ledger_transaction_id=ledger_id,
    )
    record_admin_action(
        actor=actor,
        action=f"payout.{reason}",
        target=payout,
        before=before,
        after={**_state_snapshot(payout, attempt), "event": str(event.event_uuid)},
        reason=audit_reason,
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


def sent_back(payout):
    """True when the bank returned the last transfer that was really started."""

    last = payout.attempts.exclude(status="cancelled").order_by("-sequence").first()
    return bool(last and last.status == "returned")


def details_after_return(payout):
    """The approved bank details that replace the ones the bank just refused.

    A payout stays bound to the details it was funded with. The one exception is
    a transfer the bank sent back: the traveler may correct them, and the money
    must not go to the refused account again. None when there is nothing to use.
    """

    from .payout_manual_profiles import approved_profile

    old = payout.active_instruction_version
    if payout.status != "eligible" or not old or not sent_back(payout):
        return None
    method = old.method
    new = method.current_version
    if (
        not new
        or new.sequence <= old.sequence
        or method.status != "ready"
        or new.rail != "manual"
        or new.currency != payout.payout_currency
        or not approved_profile(new.dzd_profile_revision)
    ):
        return None
    return new


@transaction.atomic
def use_new_details(*, actor, payout_id, expected_state_version):
    """Move a returned payout to the traveler's corrected, approved details."""

    from .models import PayoutInstructionConfirmation

    authorize(actor)
    payout, _, _ = _lock_payout_aggregate(payout_id)
    refuse_own_subject(actor.pk, payout.traveler_id, payout.deal.sender_id)
    new = details_after_return(payout)
    if payout.state_version != expected_state_version or new is None:
        raise ValidationError("Instruction revision conflict.")
    # Submitting the corrected details is the traveler's own confirmation.
    confirmation = PayoutInstructionConfirmation.objects.create(
        payout=payout,
        new_version=new,
        traveler=payout.traveler,
        expected_state_version=expected_state_version,
        confirmed_at=new.consent_at,
    )
    amend_instruction(
        actor=actor,
        traveler=payout.traveler,
        payout_id=payout.pk,
        new_version_id=new.pk,
        expected_state_version=expected_state_version,
        reason_code=CORRECTED_REASON,
        confirmed_at=confirmation.confirmed_at,
        confirmation_reference=confirmation.public_reference,
        reason="Bank details corrected by the traveler after the bank sent the transfer back.",
    )
    payout.refresh_from_db()
    return payout


@transaction.atomic
def prepare(*, actor, payout_id, expected_state_version):
    authorize(actor)
    payout, balance, sources = _lock_payout_aggregate(payout_id)
    refuse_own_subject(actor.pk, payout.traveler_id, payout.deal.sender_id)
    _require_rail_enabled(payout)
    _gate(payout, balance, sources)
    if payout.state_version != expected_state_version or payout.status != "eligible":
        raise ValidationError("Instruction revision conflict.")
    require_uncommitted(payout)
    if payout.attempts.filter(status="prepared").exists():
        raise ValidationError("An operator already owns this instruction.")
    if details_after_return(payout):
        raise ValidationError("Corrected bank details must be used first.")
    before = _state_snapshot(payout)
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
        payout,
        actor=actor,
        reason="manual_instruction_created",
        previous="eligible",
        before=before,
        attempt=attempt,
        audit_reason=_PREPARE_REASON,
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
    refuse_own_subject(actor.pk, payout.traveler_id, payout.deal.sender_id)
    _require_rail_enabled(payout)
    _gate(payout, balance, sources)
    attempt = _attempt(payout, actor, sequence)
    if attempt.status != "prepared" or payout.status != "scheduled":
        raise ValidationError("Instruction is not prepared.")
    _check_allocations(payout, attempt, balance, sources)
    before = _state_snapshot(payout, attempt)
    attempt.status, attempt.committed_at = "dispatch_committed", timezone.now()
    attempt.save(update_fields=["status", "committed_at"])
    payout.status = "processing"
    payout.save(update_fields=["status"])
    _event(
        payout,
        actor=actor,
        reason="manual_instruction_committed",
        previous="scheduled",
        before=before,
        attempt=attempt,
        audit_reason=_BEGIN_REASON,
    )
    notify_payout_state(payout, "processing")
    return payout


@transaction.atomic
def release(*, actor, payout_id, sequence, reason):
    authorize(actor)
    reason = _validate_reason(
        reason, "Enter a reason of 1 to 500 characters for releasing this claim."
    )
    payout, _, _ = _lock_payout_aggregate(payout_id)
    _require_rail_enabled(payout)
    from .mode_safety import require_object_mode

    require_object_mode(payout.provider_mode)
    attempt = _attempt(payout, actor, sequence)
    if attempt.status != "prepared" or attempt.committed_at:
        raise ValidationError("Committed instructions require recovery review.")
    from .models import PayoutFundingRelease

    before = _state_snapshot(payout, attempt)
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
    _event(
        payout,
        actor=actor,
        reason="manual_preparation_released",
        previous=previous,
        before=before,
        attempt=attempt,
        audit_reason=reason,
    )
    return payout


@transaction.atomic
def confirm(
    *, actor, payout_id, sequence, evidence_reference, settled=False, confirmed=False
):
    authorize(actor)
    if confirmed is not True or type(settled) is not bool:
        raise ValidationError("Explicit exact-transfer attestation is required.")
    payout, balance, sources = _lock_payout_aggregate(payout_id)
    refuse_own_subject(actor.pk, payout.traveler_id, payout.deal.sender_id)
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
    sent_before = _state_snapshot(payout, attempt)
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
        before=sent_before,
        attempt=attempt,
        audit_reason=_SENT_REASON,
    )
    if settled:
        from .ledger import record_payout

        settled_before = _state_snapshot(payout, attempt)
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
            before=settled_before,
            attempt=attempt,
            audit_reason=_SETTLED_REASON,
        )
    notify_payout_state(payout, "paid" if settled else "sent")
    return payout


def _require_fresh(request):
    window = fresh_until(request)
    if window is None or window <= timezone.now():
        raise PermissionDenied("A fresh two-step verification is required.")


def _committed_attempt_matches(payout, attempt, allowed_from):
    return bool(
        attempt is not None
        and attempt.rail == "manual"
        and payout.status in allowed_from
        and attempt.status == _CANCEL_ATTEMPT[payout.status]
        and attempt.committed_at is not None
        and attempt.operator_id is not None
        and attempt.currency == payout.payout_currency
        and attempt.provider_mode == payout.provider_mode
        and attempt.amount_eur_cents == payout.amount_eur_cents
        and attempt.instruction_version_id == payout.active_instruction_version_id
        and attempt.request_fingerprint == _identity(payout)
    )


def cancel_attempt_matches(payout, attempt):
    """True when `attempt` is the committed manual attempt for `payout` now."""

    return _committed_attempt_matches(payout, attempt, _CANCEL_FROM)


def return_attempt_matches(payout, attempt):
    """True when `attempt` is a sent or paid manual attempt for `payout` now."""

    return _committed_attempt_matches(payout, attempt, _RETURN_FROM)


def handover_attempt_matches(payout, attempt):
    """True when `attempt` is a live manual attempt that can change operator."""

    if attempt is None or attempt.status not in _HANDOVER_PAYOUT_STATUSES:
        return False
    committed_ok = (
        attempt.committed_at is None
        if attempt.status == "prepared"
        else attempt.committed_at is not None
    )
    return bool(
        attempt.rail == "manual"
        and payout.status in _HANDOVER_PAYOUT_STATUSES[attempt.status]
        and committed_ok
        and attempt.operator_id is not None
        and attempt.currency == payout.payout_currency
        and attempt.provider_mode == payout.provider_mode
        and attempt.amount_eur_cents == payout.amount_eur_cents
        and attempt.instruction_version_id == payout.active_instruction_version_id
        and attempt.request_fingerprint == _identity(payout)
    )


def _unreversed_payout_settlements(payout):
    from .models import LedgerTransaction

    settlements = list(
        LedgerTransaction.objects.filter(
            kind=LedgerTransaction.Kind.PAYOUT, entries__payout_id=payout.pk
        )
        .distinct()
        .order_by("pk")
    )
    if not settlements:
        return []
    reversed_ids = set(
        LedgerTransaction.objects.filter(
            reverses_id__in=[row.pk for row in settlements]
        ).values_list("reverses_id", flat=True)
    )
    return [row for row in settlements if row.pk not in reversed_ids]


def _assert_no_live_settlement(payout):
    from .models import LedgerEntry

    if _unreversed_payout_settlements(payout):
        raise ValidationError("Payout settlement ledger is missing or inconsistent.")
    totals = {}
    for entry in LedgerEntry.objects.filter(payout_id=payout.pk):
        totals[entry.account] = totals.get(entry.account, 0) + entry.amount_eur_cents
    if any(totals.values()):
        raise ValidationError("Payout settlement ledger is missing or inconsistent.")


def _undo_replay_or_conflict(
    payout,
    attempt,
    *,
    expected_state_version,
    sequence,
    reason,
    actor_id,
    action,
    flag_key,
    event_code,
    allowed_from,
    final_attempt_status,
    conflict_reason_message,
    evidence_reference=None,
):
    """Return the payout for an exact retry, or None when this is not a retry."""

    if (
        payout.state_version != expected_state_version + 2
        or payout.status != "eligible"
    ):
        return None
    audit = None
    for row in AdminAuditLog.objects.filter(
        action=action,
        target_type="finance.payout",
        target_id=str(payout.pk),
    ).order_by("-created_at", "-id"):
        after = row.after or {}
        if (
            after.get("expected_state_version") == expected_state_version
            and after.get("attempt_sequence") == sequence
            and after.get(flag_key) is True
        ):
            audit = row
            break
    if audit is None:
        raise ValidationError("Instruction revision conflict.")
    if audit.actor_id != actor_id:
        raise ValidationError("Instruction revision conflict.")
    if audit.reason != reason:
        raise ValidationError(conflict_reason_message)
    if evidence_reference is not None and (
        (audit.after or {}).get("evidence_reference") != str(evidence_reference)
    ):
        raise ValidationError("Return replay conflicts with the recorded evidence.")
    if (
        attempt.status != final_attempt_status
        or payout.attempts.filter(sequence__gt=sequence).exists()
        or payout.attempts.exclude(pk=attempt.pk)
        .exclude(status__in=_ENDED_ATTEMPT_STATUSES)
        .exists()
    ):
        raise ValidationError("Instruction revision conflict.")
    events = {
        event.sequence: event
        for event in PayoutEvent.objects.select_related("evidence").filter(
            payout=payout,
            sequence__in=(expected_state_version + 1, expected_state_version + 2),
        )
    }
    first = events.get(expected_state_version + 1)
    second = events.get(expected_state_version + 2)
    if (
        first is None
        or second is None
        or first.previous_state not in allowed_from
        or first.new_state != "failed"
        or first.reason_code != event_code
        or second.previous_state != "failed"
        or second.new_state != "eligible"
        or second.reason_code != _REQUEUE_EVENT
        or first.actor_id != audit.actor_id
        or second.actor_id != audit.actor_id
        or (
            evidence_reference is not None
            and (
                not first.evidence_id
                or str(first.evidence.public_reference) != str(evidence_reference)
            )
        )
    ):
        raise ValidationError("Instruction revision conflict.")
    return payout


def _reverse_paid_settlement(payout, attempt, *, note):
    """Post the exact two-leg reversal once, or refuse an inconsistent ledger."""

    from . import ledger
    from .models import (
        LedgerAccount,
        LedgerEntry,
        LedgerTransaction,
        ManualPayoutReceipt,
    )

    completed = list(
        ManualPayoutReceipt.objects.filter(
            attempt=attempt, completed_attested=True
        ).select_related("evidence")
    )
    receipt_evidence_ids = {receipt.evidence_id for receipt in completed}
    settled = [
        event
        for event in PayoutEvent.objects.filter(
            payout=payout,
            reason_code="manual_transfer_settled",
            previous_state="sent",
            new_state="paid",
            ledger_transaction__isnull=False,
        )
        .select_related("ledger_transaction", "evidence")
        .order_by("-sequence")
        if event.evidence_id in receipt_evidence_ids
    ]
    if len(completed) != 1 or len(settled) != 1:
        raise ValidationError("Payout settlement ledger is missing or inconsistent.")
    event = settled[0]
    original = event.ledger_transaction
    if (
        original is None
        or original.kind != LedgerTransaction.Kind.PAYOUT
        or original.reverses_id is not None
        or original.provider_mode != payout.provider_mode
        or event.actor_id != attempt.operator_id
        or completed[0].evidence_id != event.evidence_id
        or payout.reference
        != f"manual:{attempt.pk}:{event.evidence.public_reference}"
    ):
        raise ValidationError("Payout settlement ledger is missing or inconsistent.")
    entries = list(original.entries.order_by("pk"))
    if len(entries) != 2 or any(
        entry.currency != "EUR"
        or entry.payout_id != payout.pk
        or entry.deal_id != payout.deal_id
        or entry.order_id is not None
        or entry.attempt_id is not None
        or entry.refund_id is not None
        for entry in entries
    ):
        raise ValidationError("Payout settlement ledger is missing or inconsistent.")
    if {
        entry.account: (entry.amount_eur_cents, entry.user_id) for entry in entries
    } != {
        LedgerAccount.TRAVELER_PAYABLE: (attempt.amount_eur_cents, payout.traveler_id),
        LedgerAccount.PROVIDER_CLEARING: (-attempt.amount_eur_cents, None),
    }:
        raise ValidationError("Payout settlement ledger is missing or inconsistent.")
    totals = {}
    for entry in LedgerEntry.objects.filter(payout_id=payout.pk):
        totals[entry.account] = totals.get(entry.account, 0) + entry.amount_eur_cents
    if totals != {
        LedgerAccount.TRAVELER_PAYABLE: attempt.amount_eur_cents,
        LedgerAccount.PROVIDER_CLEARING: -attempt.amount_eur_cents,
    }:
        raise ValidationError("Payout settlement ledger is missing or inconsistent.")
    if _unreversed_payout_settlements(payout) != [original]:
        raise ValidationError("Payout settlement ledger is missing or inconsistent.")
    reversal_key = f"payout_reversal:{payout.pk}:{attempt.pk}"
    if (
        LedgerTransaction.objects.filter(reverses_id=original.pk).exists()
        or LedgerTransaction.objects.filter(key=reversal_key).exists()
    ):
        raise ValidationError("Payout settlement ledger is missing or inconsistent.")
    posted = ledger.record_correction(
        key=reversal_key,
        note=note,
        reverses_id=original.pk,
        legs=[
            ledger.Leg(
                account=entry.account,
                amount_eur_cents=-entry.amount_eur_cents,
                user_id=entry.user_id,
                order_id=entry.order_id,
                attempt_id=entry.attempt_id,
                refund_id=entry.refund_id,
                payout_id=entry.payout_id,
                deal_id=entry.deal_id,
                note=entry.note,
            )
            for entry in entries
        ],
    )
    if not posted.created:
        raise ValidationError("Payout settlement ledger is missing or inconsistent.")
    return posted.transaction_id


def _require_privileged_actor(request, *, payout_id, expected_state_version, sequence):
    _require_fresh(request)
    request_actor = getattr(request, "user", None)
    if request_actor is None or not getattr(request_actor, "is_authenticated", False):
        raise PermissionDenied("Staff sign-in required.")
    actor_id = request_actor.pk
    actor_epoch = getattr(request_actor, "session_epoch", None)
    if type(expected_state_version) is not int or expected_state_version < 0:
        raise ValidationError("Instruction revision conflict.")
    if type(sequence) is not int or sequence < 1:
        raise ValidationError("Instruction revision conflict.")
    if type(payout_id) is not int or payout_id < 1:
        raise ValidationError("Unknown manual payout.")

    users = get_user_model().objects
    try:
        actor = users.select_for_update(no_key=True).get(pk=actor_id)
    except get_user_model().DoesNotExist:
        raise PermissionDenied("Staff sign-in required.") from None
    if actor.session_epoch != actor_epoch or not has_all_admin_permissions(
        actor, "cancel_manual_payouts"
    ):
        raise PermissionDenied("Payout capability required.")
    authorize(actor)
    return actor


def _lock_manual_for_privileged(
    request, *, actor, payout_id, sequence, not_manual_message
):
    from config.settings.payments import payment_mode
    from .mode_safety import require_object_mode

    payout, balance, sources = _lock_payout_aggregate(payout_id)
    _require_fresh(request)

    if payout.provider_mode != payment_mode(settings):
        raise ValidationError(
            "A versioned manual payout in this payment environment is required."
        )
    require_object_mode(payout.provider_mode)
    if payout.method != "manual":
        raise ValidationError(not_manual_message)
    if (
        not payout.snapshot_version
        or not payout.active_instruction_version_id
        or payout.payout_currency not in ("DZD", "EUR")
    ):
        raise ValidationError(
            "A versioned manual payout in this payment environment is required."
        )
    refuse_own_subject(actor.pk, payout.traveler_id, payout.deal.sender_id)

    try:
        attempt = payout.attempts.select_for_update(no_key=True).get(
            sequence=sequence, rail="manual"
        )
    except PayoutAttempt.DoesNotExist:
        raise ValidationError("Instruction revision conflict.") from None
    return payout, balance, sources, attempt


def _undo_committed_attempt(
    *,
    payout,
    attempt,
    balance,
    sources,
    actor,
    expected_state_version,
    sequence,
    reason,
    allowed_from,
    event_code,
    attempt_final_status,
    reversal_note,
    audit_action,
    extra_after,
    dispute_message,
    hold_message,
    state_message,
    evidence=None,
    notify_code=None,
):
    """Reverse a committed manual attempt once and return the payout to eligible."""

    from .models import PayoutFundingRelease
    from apps.disputes.models import Dispute

    if payout.status == "frozen" or payout.deal.disputes.filter(
        status__in=Dispute.ACTIVE_STATUSES
    ).exists():
        raise ValidationError(dispute_message)
    if active_holds(payout).exists():
        raise ValidationError(hold_message)
    if payout.status not in allowed_from:
        raise ValidationError(state_message)
    if payout.state_version != expected_state_version:
        raise ValidationError("Instruction revision conflict.")
    if (
        payout.traveler_id != payout.deal.traveler_id
        or payout.attempts.filter(sequence__gt=sequence).exists()
        or payout.attempts.exclude(pk=attempt.pk)
        .exclude(status__in=_ENDED_ATTEMPT_STATUSES)
        .exists()
        or payout.funding_allocations.filter(release__isnull=True)
        .exclude(attempt=attempt)
        .exists()
        or not _committed_attempt_matches(payout, attempt, allowed_from)
    ):
        raise ValidationError("Manual attempt does not match the current payout.")
    _check_allocations(payout, attempt, balance, sources)

    reversal_id = None
    if payout.status == "paid":
        reversal_id = _reverse_paid_settlement(payout, attempt, note=reversal_note)
    else:
        _assert_no_live_settlement(payout)

    releases = 0
    for allocation in payout.funding_allocations.select_for_update(
        no_key=True, of=("self",)
    ).filter(attempt=attempt, release__isnull=True).order_by("pk"):
        PayoutFundingRelease.objects.create(
            allocation=allocation,
            reason_code=event_code[:64],
            actor=actor,
        )
        releases += 1

    previous = payout.status
    before = {
        **_state_snapshot(payout, attempt),
        "scheduled_for": (
            payout.scheduled_for.isoformat() if payout.scheduled_for else None
        ),
        "sent_at": payout.sent_at.isoformat() if payout.sent_at else None,
        "paid_at": payout.paid_at.isoformat() if payout.paid_at else None,
        "reference": payout.reference,
    }
    payout.status = "failed"
    payout.save(update_fields=["status", "updated_at"])
    first_event = append_event_locked(
        payout,
        previous=previous,
        reason=event_code,
        actor=actor,
        evidence=evidence,
        ledger_transaction_id=reversal_id,
    )
    attempt.status = attempt_final_status
    if attempt_final_status == "returned" and attempt.result_at is None:
        attempt.result_at = timezone.now()
        attempt.save(update_fields=["status", "result_at"])
    else:
        attempt.save(update_fields=["status"])

    payout.status = "eligible"
    payout.scheduled_for = None
    payout.sent_at = None
    payout.paid_at = None
    payout.settled_at = None
    payout.settlement_basis = ""
    payout.reference = ""
    payout.provider_payout_id = ""
    payout.admin_actor = None
    payout.next_action_at = None
    payout.failure_code = ""
    payout.save(
        update_fields=[
            "status",
            "scheduled_for",
            "sent_at",
            "paid_at",
            "settled_at",
            "settlement_basis",
            "reference",
            "provider_payout_id",
            "admin_actor",
            "next_action_at",
            "failure_code",
            "updated_at",
        ]
    )
    append_event_locked(
        payout, previous="failed", reason=_REQUEUE_EVENT, actor=actor
    )

    notified = bool(notify_code)
    record_admin_action(
        actor=actor,
        action=audit_action,
        target=payout,
        before=before,
        after={
            **_state_snapshot(payout, attempt),
            "expected_state_version": expected_state_version,
            "released_allocations": releases,
            "reversal_transaction_id": reversal_id,
            "traveler_notified": notified,
            "event": str(first_event.event_uuid),
            **extra_after,
        },
        reason=reason,
    )
    if notified:
        notify_payout_state(payout, notify_code)
    return payout


@transaction.atomic
def cancel_unsent(
    *,
    request,
    payout_id,
    expected_state_version,
    sequence,
    reason,
    unsent=None,
):
    """Cancel a committed manual attempt staff attest never left the bank.

    Attestation only: no payment provider is called. The attempt is cancelled
    and its funding released; a paid attempt is reversed in the ledger.
    """

    _require_fresh(request)
    if unsent is not True:
        raise ValidationError(
            "Explicit attestation that no money left the bank is required."
        )
    reason = _validate_reason(
        reason,
        "Enter a reason of 1 to 500 characters for cancelling this payout.",
    )
    actor = _require_privileged_actor(
        request,
        payout_id=payout_id,
        expected_state_version=expected_state_version,
        sequence=sequence,
    )
    payout, balance, sources, attempt = _lock_manual_for_privileged(
        request,
        actor=actor,
        payout_id=payout_id,
        sequence=sequence,
        not_manual_message="Only manual payouts can be cancelled.",
    )
    replay = _undo_replay_or_conflict(
        payout,
        attempt,
        expected_state_version=expected_state_version,
        sequence=sequence,
        reason=reason,
        actor_id=actor.pk,
        action=_CANCEL_ACTION,
        flag_key="unsent",
        event_code=_CANCEL_EVENT,
        allowed_from=_CANCEL_FROM,
        final_attempt_status="cancelled",
        conflict_reason_message=(
            "Cancellation replay conflicts with the recorded reason."
        ),
    )
    if replay is not None:
        return replay
    return _undo_committed_attempt(
        payout=payout,
        attempt=attempt,
        balance=balance,
        sources=sources,
        actor=actor,
        expected_state_version=expected_state_version,
        sequence=sequence,
        reason=reason,
        allowed_from=_CANCEL_FROM,
        event_code=_CANCEL_EVENT,
        attempt_final_status="cancelled",
        reversal_note=f"Manual payout #{payout.pk} cancelled unsent",
        audit_action=_CANCEL_ACTION,
        extra_after={"unsent": True},
        dispute_message="A dispute or hold prevents cancellation.",
        hold_message="A finance hold prevents cancellation.",
        state_message="Payout state prevents cancellation.",
        notify_code="eligible" if payout.status in ("sent", "paid") else None,
    )


@transaction.atomic
def record_returned(
    *,
    request,
    payout_id,
    expected_state_version,
    sequence,
    reason,
    evidence_reference,
    returned=None,
):
    """Record a bank return of the full amount with bank-document evidence."""

    from .models import ManualPayoutReceipt

    _require_fresh(request)
    if returned is not True:
        raise ValidationError(
            "Explicit attestation that the full amount is back in Wassla's bank account is required."
        )
    reason = _validate_reason(
        reason,
        "Enter a reason of 1 to 500 characters for recording this bank return.",
    )
    evidence_uuid = _parse_uuid(
        evidence_reference, message="A bank return document is required."
    )
    actor = _require_privileged_actor(
        request,
        payout_id=payout_id,
        expected_state_version=expected_state_version,
        sequence=sequence,
    )
    payout, balance, sources, attempt = _lock_manual_for_privileged(
        request,
        actor=actor,
        payout_id=payout_id,
        sequence=sequence,
        not_manual_message="Only manual payouts can record a bank return.",
    )
    replay = _undo_replay_or_conflict(
        payout,
        attempt,
        expected_state_version=expected_state_version,
        sequence=sequence,
        reason=reason,
        actor_id=actor.pk,
        action=_RETURN_ACTION,
        flag_key="returned",
        event_code=_RETURN_EVENT,
        allowed_from=_RETURN_FROM,
        final_attempt_status="returned",
        conflict_reason_message="Return replay conflicts with the recorded reason.",
        evidence_reference=evidence_uuid,
    )
    if replay is not None:
        return replay
    evidence = (
        PayoutEvidence.objects.select_for_update(no_key=True)
        .filter(
            public_reference=evidence_uuid,
            owner=actor,
            purpose="return_evidence",
            upload_state="complete",
        )
        .first()
    )
    if evidence is None or not evidence.digest or not evidence.object_key:
        raise ValidationError("Stored bank return document is required.")
    if (
        PayoutEvent.objects.filter(evidence=evidence).exists()
        or ManualPayoutReceipt.objects.filter(evidence=evidence).exists()
    ):
        raise ValidationError("Bank return document has already been used.")
    require_available_evidence(evidence)
    return _undo_committed_attempt(
        payout=payout,
        attempt=attempt,
        balance=balance,
        sources=sources,
        actor=actor,
        expected_state_version=expected_state_version,
        sequence=sequence,
        reason=reason,
        allowed_from=_RETURN_FROM,
        event_code=_RETURN_EVENT,
        attempt_final_status="returned",
        reversal_note=f"Manual payout #{payout.pk} returned by bank",
        audit_action=_RETURN_ACTION,
        extra_after={
            "returned": True,
            "evidence_reference": str(evidence.public_reference),
        },
        dispute_message="A dispute or hold prevents recording a bank return.",
        hold_message="A finance hold prevents recording a bank return.",
        state_message="Payout state prevents recording a bank return.",
        evidence=evidence,
        notify_code="returned",
    )


def _handover_replay_or_conflict(
    payout, attempt, *, expected_state_version, sequence, reason, actor_id, checked
):
    if payout.state_version != expected_state_version + 1:
        return None
    audit = None
    for row in AdminAuditLog.objects.filter(
        action=_HANDOVER_ACTION,
        target_type="finance.payout",
        target_id=str(payout.pk),
    ).order_by("-created_at", "-id"):
        after = row.after or {}
        if (
            after.get("expected_state_version") == expected_state_version
            and after.get("attempt_sequence") == sequence
        ):
            audit = row
            break
    if audit is None:
        return None
    if audit.actor_id != actor_id or attempt.operator_id != actor_id:
        raise ValidationError("Instruction revision conflict.")
    if audit.reason != reason:
        raise ValidationError("Handover replay conflicts with the recorded reason.")
    if attempt.status in ("dispatch_committed", "sent") and checked is not True:
        raise ValidationError(
            "Explicit attestation that you checked Wassla's bank account is required."
        )
    if (
        not handover_attempt_matches(payout, attempt)
        or not PayoutEvent.objects.filter(
            payout=payout,
            sequence=expected_state_version + 1,
            reason_code=_HANDOVER_EVENT,
            actor_id=actor_id,
            previous_state=payout.status,
            new_state=payout.status,
        ).exists()
    ):
        raise ValidationError("Instruction revision conflict.")
    return payout


@transaction.atomic
def take_over(
    *,
    request,
    payout_id,
    sequence,
    expected_state_version,
    reason,
    checked=None,
):
    """Hand over a live manual attempt to another authorized Finance operator."""

    _require_fresh(request)
    reason = _validate_reason(
        reason,
        "Enter a reason of 1 to 500 characters for taking over this payout.",
    )
    actor = _require_privileged_actor(
        request,
        payout_id=payout_id,
        expected_state_version=expected_state_version,
        sequence=sequence,
    )
    payout, _, _, attempt = _lock_manual_for_privileged(
        request,
        actor=actor,
        payout_id=payout_id,
        sequence=sequence,
        not_manual_message="Only manual payouts can be handed over.",
    )
    replay = _handover_replay_or_conflict(
        payout,
        attempt,
        expected_state_version=expected_state_version,
        sequence=sequence,
        reason=reason,
        actor_id=actor.pk,
        checked=checked,
    )
    if replay is not None:
        return replay
    if payout.state_version != expected_state_version:
        raise ValidationError("Instruction revision conflict.")
    if (
        payout.traveler_id != payout.deal.traveler_id
        or payout.attempts.filter(sequence__gt=sequence).exists()
        or payout.attempts.exclude(pk=attempt.pk)
        .exclude(status__in=_ENDED_ATTEMPT_STATUSES)
        .exists()
        or not handover_attempt_matches(payout, attempt)
    ):
        raise ValidationError("Payout state prevents handover.")
    if attempt.operator_id == actor.pk:
        raise ValidationError("You already own this instruction.")
    if attempt.status in ("dispatch_committed", "sent") and checked is not True:
        raise ValidationError(
            "Explicit attestation that you checked Wassla's bank account is required."
        )
    before = _state_snapshot(payout, attempt)
    # Write the handover event first so the PostgreSQL attempt guard sees it at
    # the payout's new state_version before operator_id changes.
    event = append_event_locked(
        payout,
        previous=payout.status,
        reason=_HANDOVER_EVENT,
        actor=actor,
    )
    attempt.operator = actor
    attempt.save(update_fields=["operator"])
    record_admin_action(
        actor=actor,
        action=_HANDOVER_ACTION,
        target=payout,
        before=before,
        after={
            **_state_snapshot(payout, attempt),
            "expected_state_version": expected_state_version,
            "checked": checked is True,
            "event": str(event.event_uuid),
        },
        reason=reason,
    )
    return payout
