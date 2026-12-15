"""Replacing the retired destination of an existing, still-local EUR obligation."""

import hashlib
import json
from dataclasses import dataclass
from datetime import timedelta

from django.conf import settings
from django.core.exceptions import PermissionDenied, ValidationError
from django.db.models import Q
from django.utils import timezone

from apps.admin_panel.permissions import refuse_own_subject
from apps.core.financial_locks import lock_payout_method_set
from apps.disputes.models import Dispute

from . import payout_execution as execution
from .models import (
    Payout,
    PayoutMethodVersion,
    PayoutProviderOperation,
    StripePayoutAccount,
)
from .payout_accounts import account_country, evaluate_readiness, in_this_environment, refresh_account
from .providers.base import ProviderError
from .payout_domain import active_holds, amend_instruction, confirm_instruction
from .payout_profiles import _traveler, member_refusal, require_capabilities

REPLACEMENT = "account_retired_replacement"


def masked_destination(account):
    value = account.provider_account_id
    suffix = f" {value[-4:]}" if len(value) > 12 and value[-4:].isalnum() else ""
    return f"{account_country(account)} ••••{suffix}"


def _changed():
    return ValidationError(
        "This payout or destination has changed. Review it again.",
        code="payout_destination_changed",
    )


@dataclass(frozen=True)
class Change:
    payout: Payout
    version: PayoutMethodVersion
    allocations: tuple

    def fingerprint(self):
        old = self.payout.active_instruction_version
        facts = [
            self.payout.pk, self.payout.traveler_id, self.payout.payout_amount_minor,
            self.payout.payout_currency, old.pk, old.stripe_account.external_account_id,
            self.version.pk, self.version.stripe_account.external_account_id,
            account_country(self.version.stripe_account),
        ]
        return hashlib.sha256(json.dumps(facts).encode()).hexdigest()

    def confirmation(self):
        row = self.payout.instruction_confirmations.order_by("-pk").first()
        if (
            not row or row.traveler_id != self.payout.traveler_id
            or row.new_version_id != self.version.pk
            or row.destination_fingerprint != self.fingerprint()
        ):
            return None
        # Only the worker's daily check of the same retired account is harmless.
        delta = self.payout.state_version - row.expected_state_version
        if delta and self.payout.events.filter(
            sequence__gt=row.expected_state_version, actor__isnull=True,
        ).filter(
            Q(previous_state="blocked", new_state="eligible", reason_code="block_recheck")
            | Q(previous_state="eligible", new_state="blocked", reason_code="account_missing")
        ).count() != delta:
            return None
        return row

    def needs_refresh(self):
        checked = self.version.stripe_account.readiness_checked_at
        return checked < timezone.now() - timedelta(seconds=execution.READINESS_MAX_AGE_SECONDS)


def _local_allocations(payout, *, lock):
    """An intent may be cancelled only before any provider request."""
    attempts = payout.attempts.order_by("pk")
    allocations = payout.funding_allocations.filter(release__isnull=True).order_by("pk")
    operations = PayoutProviderOperation.objects.filter(
        Q(attempt__payout=payout) | Q(funding_allocation__payout=payout)
    ).order_by("pk")
    if lock:
        attempts = attempts.select_for_update(no_key=True)
        allocations = allocations.select_for_update(of=("self",), no_key=True)
        operations = operations.select_for_update(of=("self",), no_key=True)
    if payout.disbursement_allocations.exists():
        raise _changed()
    prepared = set()
    for attempt in attempts:
        if (
            attempt.status not in ("prepared", "cancelled")
            or attempt.committed_at
            or attempt.provider_request_id
            or attempt.result_at
            or attempt.fencing_generation
        ):
            raise _changed()
        if attempt.status == "prepared":
            if attempt.instruction_version_id != payout.active_instruction_version_id:
                raise _changed()
            prepared.add(attempt.pk)
    slices = tuple(allocations)
    if any(row.attempt_id not in prepared for row in slices):
        raise _changed()
    for op in operations:
        if (
            op.kind != "transfer_create"
            or op.status != "prepared"
            or op.first_request_at
            or op.last_request_at
            or op.provider_request_id
            or op.provider_object_id
            or op.disbursement_id
            or op.response_code
            or op.provider_object_status
            or op.balance_transaction_id
            or op.destination_payment_id
            or op.reconciled_at
        ):
            raise _changed()
    return slices


def _candidate(payout, *, lock=False, allow_stale=False):
    old = payout.active_instruction_version
    if (
        not settings.PAYOUT_PROFILES_ENABLED
        or not settings.STRIPE_CONNECT_ENABLED
        or payout.method != "stripe_transfer"
        or payout.payout_currency != "EUR"
        or not payout.snapshot_version
        or not payout.snapshot_at
        or not payout.amount_eur_cents
        or payout.payout_amount_minor != payout.amount_eur_cents
        or payout.status not in ("not_eligible", "eligible", "blocked", "scheduled")
        or payout.block_reason not in ("", "payout_setup_required", "account_missing")
        or (payout.status == "blocked" and not payout.block_reason)
        or not old
        or not old.stripe_account_id
        or old.rail != payout.method
        or old.currency != "EUR"
        or member_refusal(payout.traveler)
    ):
        raise _changed()
    if lock:
        methods = lock_payout_method_set(payout.traveler_id)
        method = next((m for m in methods if m.pk == old.method_id), None)
    else:
        method = old.method
    if (
        not method
        or method.traveler_id != payout.traveler_id
        or not method.enabled
        or method.method != "stripe_connect"
        or method.currency != "EUR"
        or method.status != "ready"
    ):
        raise _changed()
    new = method.current_version
    if (
        not new
        or new.method_id != method.pk
        or new.sequence <= old.sequence
        or new.currency != "EUR"
        or new.rail != payout.method
        or not new.stripe_account_id
        or old.stripe_account_id == new.stripe_account_id
    ):
        raise _changed()

    rows = StripePayoutAccount.objects.filter(
        pk__in=(old.stripe_account_id, new.stripe_account_id)
    ).order_by("pk")
    if lock:
        rows = rows.select_for_update(no_key=True)
    accounts = {a.pk: a for a in rows}
    if len(accounts) != 2 or any(
        a.traveler_id != payout.traveler_id
        or a.provider_mode != payout.provider_mode
        or not a.platform_id
        or not in_this_environment(a)
        for a in accounts.values()
    ):
        raise _changed()
    old.stripe_account = accounts[old.stripe_account_id]
    account = new.stripe_account = accounts[new.stripe_account_id]
    now = timezone.now()
    if (
        old.stripe_account.active
        or not account.active
        or account.status != "ready"
        or not account.readiness_checked_at
        or account.readiness_checked_at > now
        or not evaluate_readiness(account).ready
        or active_holds(payout).exists()
        or payout.deal.disputes.filter(status__in=Dispute.ACTIVE_STATUSES).exists()
    ):
        raise _changed()
    change = Change(payout, new, _local_allocations(payout, lock=lock))
    if not allow_stale and change.needs_refresh():
        raise _changed()
    return change


def lock_change(seed, new_version_id, expected_state_version, *, reviewer=None):
    """Revalidate after locking the trip, traveler, orders, captures and payout."""
    try:
        payout, balance, sources = execution._lock_payout_aggregate(
            seed.pk, lock_traveler=True
        )
    except execution.PayoutBlocked as exc:
        raise _changed() from exc
    if (
        payout.traveler_id != seed.traveler_id
        or payout.traveler_id != payout.deal.traveler_id
        or (not reviewer and payout.state_version != expected_state_version)
    ):
        raise _changed()
    _traveler(payout.traveler)
    if reviewer:
        refuse_own_subject(reviewer.pk, payout.traveler_id, payout.deal.sender_id)
    change = _candidate(payout, lock=True)
    if change.version.pk != new_version_id:
        raise _changed()
    if reviewer:
        # Replan only after undoing these exact local reservations. Any shortfall
        # rolls the releases back along with the amendment.
        source_ids = {s.pk for s in sources}
        if any(row.source_attempt_id not in source_ids for row in change.allocations):
            raise _changed()
        for allocation in change.allocations:
            execution.release_allocation(allocation, reason=REPLACEMENT, actor=reviewer)
        try:
            execution.plan_source_slices(
                payout, balance_order=balance, locked_sources=sources
            )
        except execution.PayoutBlocked as exc:
            raise _changed() from exc
    return change


def _refresh(change):
    if change.needs_refresh():
        # Fetch outside financial locks. The refresh locks the method and account,
        # then the caller relocks and rechecks readiness and the exact change.
        try:
            refresh_account(change.version.stripe_account)
        except ProviderError as exc:
            raise _changed() from exc


def destination_change(payout):
    try:
        change = _candidate(payout, allow_stale=True)
        confirmed = change.confirmation() is not None
        if not confirmed and change.needs_refresh():
            _refresh(change)
            change = _candidate(Payout.objects.get(pk=payout.pk))
    except ValidationError:
        return None
    return {
        "version_id": str(change.version.public_reference),
        "masked_destination": masked_destination(change.version.stripe_account),
        "expected_state_version": change.payout.state_version,
        "confirmed": confirmed,
    }


def confirm_change(*, actor, payout, new_version_id, expected_state_version):
    if payout.traveler_id != actor.pk:
        raise PermissionDenied("Payout owner confirmation required.")
    change = _candidate(payout, allow_stale=True)
    if change.version.pk != new_version_id or payout.state_version != expected_state_version:
        raise _changed()
    _refresh(change)
    return confirm_instruction(
        actor=actor,
        payout_id=payout.pk,
        new_version_id=new_version_id,
        expected_state_version=expected_state_version,
    )


def review_change(payout):
    try:
        change = _candidate(payout, allow_stale=True)
    except ValidationError:
        return None
    confirmation = change.confirmation()
    if not confirmation:
        return None
    return {
        "confirmation_reference": str(confirmation.public_reference),
        "old_destination": masked_destination(
            payout.active_instruction_version.stripe_account
        ),
        "new_destination": masked_destination(change.version.stripe_account),
        "holder_country": account_country(change.version.stripe_account),
        "confirmed_at": confirmation.confirmed_at,
        "checked_at": change.version.stripe_account.readiness_checked_at,
        "needs_refresh": change.needs_refresh(),
    }


def approve_change(*, actor, payout_id, confirmation_reference, reason):
    require_capabilities(actor, "review_payout_profiles", "view_payout_sensitive")
    payout = Payout.objects.select_related("deal").get(pk=payout_id)
    refuse_own_subject(actor.pk, payout.traveler_id, payout.deal.sender_id)
    change = _candidate(payout, allow_stale=True)
    confirmation = change.confirmation()
    if not confirmation or str(confirmation.public_reference) != str(confirmation_reference):
        raise _changed()
    if not reason.strip() or len(reason.strip()) > 500:
        raise ValidationError("Enter the reason for replacing the retired account.")
    _refresh(change)
    return amend_instruction(
        actor=actor,
        payout_id=payout_id,
        traveler=confirmation.traveler,
        new_version_id=confirmation.new_version_id,
        expected_state_version=confirmation.expected_state_version,
        confirmed_at=confirmation.confirmed_at,
        confirmation_reference=confirmation.public_reference,
        reason_code=REPLACEMENT,
        reason=reason,
    )


def resume_release(payout):
    """Re-evaluate locally. Only the regular worker can dispatch money."""
    from .operations import _reactivate_completed_job
    from .payout_release import evaluate_payout_release
    from .payout_setup_reconciliation import (
        SETTLEMENT_BASES,
        reevaluate_settlement_setup,
    )
    from .models import ScheduledJob

    if (
        payout.eligibility_basis in SETTLEMENT_BASES
        and not payout.deal.delivery_confirmed_at
    ):
        result = reevaluate_settlement_setup(payout_id=payout.pk)
    else:
        result = evaluate_payout_release(deal_id=payout.deal_id, reason=REPLACEMENT)
    if result in ("eligible", "payout_eligible", "settlement_eligible"):
        job = ScheduledJob.objects.select_for_update(no_key=True).get(
            key=f"payout_execute:{payout.pk}"
        )
        _reactivate_completed_job(job)
