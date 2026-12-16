"""One place where every source of truth about a payout converges.

An HTTP response, a webhook, a polling job, an operator's refresh and the
sweeper all say the same kind of thing — *this is what the provider currently
reports* — and they can arrive in any order, more than once, and years apart in
clock terms. If each of them had its own state-transition logic they would
eventually disagree, and the disagreement would be about money.

So none of them transition anything. They all call the `apply_*` functions here,
which are:

* **idempotent**, keyed on the operation or disbursement's own public reference,
  so a duplicate webhook and a re-run job record nothing the second time;
* **monotonic**, using bank states and verified return evidence so an old
  response cannot undo a settlement;
* **append-only in the ledger**, so a bank return after `paid` posts a
  compensating entry rather than deleting the settlement that really happened.

The Payout aggregate is what a person reads; the events, operations,
disbursements and ledger rows are what actually happened. When a hold freezes
the aggregate, the history keeps recording — a freeze stops new instructions,
not callbacks.
"""

from __future__ import annotations

import logging
from datetime import UTC, datetime, timedelta

from django.db import transaction
from django.db.models import Exists, F, OuterRef
from django.utils import timezone

from apps.parcels import tracking
from apps.core.financial_locks import lock_deal_lifecycle
from . import payout_accounting
from .models import (
    FinanceHold,
    PaymentProvider,
    PaymentProviderEvent,
    PayoutAttempt,
    PayoutProviderOperation,
    Payout,
    StripeDisbursement,
    StripeDisbursementAllocation,
)
from .payout_accounts import in_this_environment
from .payout_domain import active_holds, append_event_locked
from .providers.base import ProviderError, ProviderUnavailable
from .providers.stripe_connect import get_connect_gateway

logger = logging.getLogger(__name__)

#: The user-facing vocabulary H0 fixed for payout notifications. Anything not in
#: here is an internal reason code and never reaches a Traveler.
NOTIFIABLE_CODES = frozenset(
    {"eligible", "setup_required", "processing", "sent", "paid", "needs_attention", "returned"}
)

#: Stripe's documented payout statuses mapped onto the local disbursement
#: vocabulary. `paid` is the only one that discharges an obligation, and even it
#: can be followed by `failed` on a genuine bank return.
PROVIDER_STATUS = {
    "pending": StripeDisbursement.Status.PENDING,
    "in_transit": StripeDisbursement.Status.IN_TRANSIT,
    "paid": StripeDisbursement.Status.PAID,
    "failed": StripeDisbursement.Status.FAILED,
    "canceled": StripeDisbursement.Status.CANCELED,
}


# ---------------------------------------------------------------------------
# Notifications
# ---------------------------------------------------------------------------


def notify_payout_state(payout, code: str) -> None:
    """Emit one safe, deduplicated state signal for a Traveler.

    Deliberately carries no amount, no account, no Transfer id and no Payout id
    into the push payload: a lock-screen notification is the least private
    surface this system has. The in-app detail view is where an authorised owner
    sees the numbers.
    """

    if code not in NOTIFIABLE_CODES:
        return
    from apps.core import channels
    from apps.core.event_resources import deal_resources
    from apps.core.redis_bus import publish_after_commit
    from apps.notifications.models import OutboundMessage
    from apps.notifications.outbox import enqueue_message

    deal = payout.deal
    email = getattr(deal.traveler, "email", "")
    if email:
        # Keyed on the payout's own state version, so a re-run of the same
        # transition enqueues nothing and a genuine later transition gets its
        # own message. `EMAIL_ENABLED=false` leaves the row pending.
        enqueue_message(
            kind=OutboundMessage.Kind.PAYOUT_STATUS,
            key=f"payout_event:{payout.public_reference}:{payout.state_version}:{code}",
            to_email=email,
            recipient_user_id=deal.traveler_id,
            deal_id=deal.pk,
            context={
                "tracking_number": tracking.for_deal(deal),
                "payout_status": payout.status,
                "payout_event": code,
            },
        )
    publish_after_commit(
        channels.PAYOUT_STATUS_CHANGED,
        {**deal_resources(deal), "status": payout.status, "event": code,
         "payout_reference": str(payout.public_reference),
         "message_key": "payout." + {"eligible": "ready", "setup_required": "needs_attention"}.get(code, code)},
        targets=[deal.traveler_id],
        idempotency_key=f"payout:{payout.public_reference}:{payout.state_version}:{code}",
    )


def notify_profile_state(method, *, state, key):
    """Same payout channel; only terminal setup decisions notify the Traveler."""
    if state not in ("ready", "needs_attention"):
        return
    from apps.core.channels import PAYOUT_STATUS_CHANGED
    from apps.core.redis_bus import publish_after_commit

    publish_after_commit(
        PAYOUT_STATUS_CHANGED,
        {"event": f"profile_{state}", "message_key": f"payout.profile_{state}",
         "currency": method.currency},
        targets=[method.traveler_id], idempotency_key=f"payout_profile:{key}",
    )


def _transition(payout, *, target: str, reason: str, code: str = "") -> str:
    """Move the aggregate, record the event, and tell the Traveler once.

    A payout under an active hold does not move to an intermediate state: the
    fact is recorded as an event either way, but `frozen` keeps meaning "no new
    instruction may be issued". Settlement facts — `paid` and `failed` — are the
    exception, because they describe money that already moved.
    """

    if payout.status == target:
        return target
    if (
        payout.status == "frozen"
        and target not in ("paid", "failed")
    ):
        append_event_locked(payout, previous=payout.status, reason=f"{reason}_frozen")
        return payout.status
    previous = payout.status
    payout.status = target
    payout.save(update_fields=["status", "updated_at"])
    append_event_locked(payout, previous=previous, reason=reason)
    if code:
        notify_payout_state(payout, code)
    return target


def _locked_payout(payout_id: int):
    seed = Payout.objects.get(pk=payout_id)
    lock_deal_lifecycle(seed.deal_id)
    return (
        # See `payout_execution._lock_payout_aggregate`: the joined destination
        # is nullable, so the lock names the Payout row explicitly.
        Payout.objects.select_for_update(no_key=True, of=("self",))
        .select_related("deal", "active_instruction_version__stripe_account")
        .get(pk=payout_id)
    )


# ---------------------------------------------------------------------------
# Platform transfers
# ---------------------------------------------------------------------------


def _unanswered(operation, disbursement):
    """A callback may have settled the operation while the POST was in flight."""
    return PayoutProviderOperation.objects.filter(
        pk=operation.pk,
        attempt_id=operation.attempt_id,
        disbursement=disbursement,
        status__in=["committed", "unknown"],
        provider_object_id="",
    )


def mark_operation_unknown(operation, *, reason: str, disbursement=None) -> None:
    """An ambiguous external result. The reservation stands; the key stands.

    This is the state H0 insists must never be flattened into "failed". Nothing
    is released, no new idempotency key is minted, and the next run recovers
    *this* operation rather than issuing another instruction.
    """

    now = timezone.now()
    with transaction.atomic():
        payout = _locked_payout(operation.attempt.payout_id)
        if not _unanswered(operation, disbursement).update(
            status="unknown",
            failure_code=reason[:64],
            last_request_at=now,
            retry_after=now + timedelta(minutes=1),
        ):
            return
        if disbursement is not None:
            StripeDisbursement.objects.filter(pk=disbursement.pk).update(
                status=StripeDisbursement.Status.UNKNOWN, failure_code=reason[:64]
            )
        PayoutAttempt.objects.filter(
            pk=operation.attempt_id, status=PayoutAttempt.Status.DISPATCH_COMMITTED
        ).update(status=PayoutAttempt.Status.UNKNOWN)
        append_event_locked(
            payout, previous=payout.status, reason=f"external_result_unknown:{reason}"[:64]
        )
    logger.error(
        "finance.payout_operation_unknown operation=%s kind=%s reason=%s",
        operation.public_reference,
        operation.kind,
        reason,
    )


#: A `transfer_create` operation whose outcome is a settled fact.
_TRANSFER_SETTLED_STATUSES = ("accepted", "reconciled")
#: A `transfer_create` operation that may still be in flight at the provider.
_TRANSFER_OPEN_STATUSES = ("prepared", "committed", "unknown")


def _settle_transfer_slices(payout, attempt_id: int) -> None:
    """Derive the attempt, and the payout, from *all* of its transfer slices.

    One definitive refusal is only an all-or-nothing answer when every sibling
    refused too. While any sibling is accepted, or may still be in flight, part
    of this obligation may already sit in the connected account, so the attempt
    stays in a committed status and the payout goes to `failed` behind a hold:
    the amounts no longer agree and only a person can decide what is still owed.
    """

    from .payout_execution import open_execution_hold

    operations = list(
        PayoutProviderOperation.objects.filter(
            attempt_id=attempt_id, kind="transfer_create"
        )
        .only("status", "failure_code")
        .order_by("sequence")
    )
    if not operations:
        return
    now = timezone.now()
    failed = [operation for operation in operations if operation.status == "failed"]
    accepted = [
        operation
        for operation in operations
        if operation.status in _TRANSFER_SETTLED_STATUSES
    ]
    outstanding = [
        operation
        for operation in operations
        if operation.status in _TRANSFER_OPEN_STATUSES
    ]
    attempt = PayoutAttempt.objects.select_for_update(no_key=True).get(pk=attempt_id)

    if failed and (accepted or outstanding):
        open_execution_hold(payout, reason="transfer_slice_failed")
        _transition(
            payout,
            target="failed",
            reason="transfer_slice_failed",
            code="needs_attention",
        )
        return
    if failed:
        # Nothing left the platform. An intermediate sibling state may have
        # opened the partial-failure hold a moment ago; all slices refusing is
        # not that fact, so the hold is cleared with the slices' conclusion.
        FinanceHold.objects.filter(
            payout=payout,
            kind="manual",
            reason_code="transfer_slice_failed",
            cleared_at__isnull=True,
        ).update(cleared_at=now)
        if attempt.status != PayoutAttempt.Status.FAILED:
            attempt.status = PayoutAttempt.Status.FAILED
            attempt.failure_code = (failed[-1].failure_code or "transfer_rejected")[
                :64
            ]
            attempt.result_at = now
            attempt.save(update_fields=["status", "failure_code", "result_at"])
        _transition(
            payout,
            target="failed",
            reason=f"transfer_rejected:{attempt.failure_code}"[:64],
            code="needs_attention",
        )
        return
    if accepted and not outstanding:
        promoted = PayoutAttempt.objects.filter(pk=attempt_id).exclude(
            status__in=[
                PayoutAttempt.Status.ACCEPTED,
                PayoutAttempt.Status.SENT,
                PayoutAttempt.Status.SUCCEEDED,
                PayoutAttempt.Status.RETURNED,
                PayoutAttempt.Status.CANCELLED,
            ]
        ).update(status=PayoutAttempt.Status.ACCEPTED, result_at=now)
        if promoted:
            payout.next_action_at = now
            payout.save(update_fields=["next_action_at", "updated_at"])
            append_event_locked(
                payout, previous=payout.status, reason="transfer_accepted"
            )


def apply_transfer_rejected(operation, *, reason: str) -> None:
    """Stripe refused before executing. The slice becomes spendable again."""

    from .payout_execution import release_allocation

    with transaction.atomic():
        payout = _locked_payout(operation.attempt.payout_id)
        PayoutProviderOperation.objects.filter(pk=operation.pk).update(
            status="failed",
            failure_code=reason[:64],
            retry_after=None,
            last_request_at=timezone.now(),
        )
        if operation.funding_allocation_id:
            release_allocation(operation.funding_allocation, reason=reason)
        _settle_transfer_slices(payout, operation.attempt_id)


def _record_reversal(payout, current, reversed_now):
    delta = reversed_now - int(current.amount_reversed_minor)
    if delta <= 0:
        return "transfer_observed"
    payout_accounting.record_transfer_reversed(
        operation=current, payout=payout, amount_eur_cents=delta, sequence=reversed_now,
    )
    append_event_locked(payout, previous=payout.status, reason="transfer_reversed")
    return "transfer_reversed"


def apply_transfer_accepted(operation, snapshot) -> None:
    """Stripe accepted the Transfer. The money has left the platform balance."""

    now = timezone.now()
    with transaction.atomic():
        payout = _locked_payout(operation.attempt.payout_id)
        current = PayoutProviderOperation.objects.select_for_update(no_key=True).get(
            pk=operation.pk
        )
        if current.provider_object_id and current.provider_object_id != snapshot.transfer_id:
            raise ProviderError(
                "Stripe returned a different transfer for this operation identity."
            )
        first_acceptance = current.status not in ("accepted", "reconciled")
        reversed_now = int(snapshot.amount_reversed_minor)
        if reversed_now < current.amount_reversed_minor or (
            not first_acceptance and reversed_now == current.amount_reversed_minor
        ):
            return
        PayoutProviderOperation.objects.filter(pk=current.pk).update(
            status="accepted",
            provider_object_id=snapshot.transfer_id,
            provider_object_status="reversed" if snapshot.reversed else "accepted",
            provider_request_id=snapshot.request_id[:255],
            balance_transaction_id=snapshot.balance_transaction_id[:255],
            destination_payment_id=snapshot.destination_payment[:255],
            amount_reversed_minor=reversed_now,
            failure_code="",
            retry_after=None,
            last_request_at=now,
            last_observed_at=max(now, current.last_observed_at or now),
            observation_generation=int(current.observation_generation) + 1,
        )
        if first_acceptance:
            payout_accounting.record_transfer_accepted(
                operation=current,
                payout=payout,
                amount_eur_cents=int(current.amount_minor),
            )
        _record_reversal(payout, current, reversed_now)
        _settle_transfer_slices(payout, current.attempt_id)


def apply_transfer_observation(operation, snapshot) -> str:
    """Reconcile a Transfer's current provider state, including reversals."""

    now = timezone.now()
    with transaction.atomic():
        payout = _locked_payout(operation.attempt.payout_id)
        current = PayoutProviderOperation.objects.select_for_update(no_key=True).get(
            pk=operation.pk
        )
        if current.provider_object_id and current.provider_object_id != snapshot.transfer_id:
            raise ProviderError("Stripe returned a different transfer for this operation identity.")
        reversed_now = int(snapshot.amount_reversed_minor)
        # Observation times can cross while waiting for the payout lock.
        # A higher cumulative reversal is always new money evidence.
        if reversed_now < current.amount_reversed_minor or (
            reversed_now == current.amount_reversed_minor
            and current.last_observed_at and current.last_observed_at > now
        ):
            return "superseded_by_newer_observation"
        PayoutProviderOperation.objects.filter(pk=current.pk).update(
            provider_object_id=snapshot.transfer_id,
            provider_object_status="reversed" if snapshot.reversed else "accepted",
            amount_reversed_minor=reversed_now,
            balance_transaction_id=snapshot.balance_transaction_id[:255],
            destination_payment_id=snapshot.destination_payment[:255],
            last_observed_at=max(now, current.last_observed_at or now),
            observation_generation=int(current.observation_generation) + 1,
            reconciled_at=now,
        )
        note = _record_reversal(payout, current, reversed_now)
        _settle_transfer_slices(payout, current.attempt_id)
    return note


# ---------------------------------------------------------------------------
# Bank payouts
# ---------------------------------------------------------------------------


def _active_allocations(disbursement):
    return list(
        StripeDisbursementAllocation.objects.select_related("payout__active_instruction_version", "attempt")
        .filter(disbursement=disbursement, active=True)
        .order_by("pk")
    )


def apply_bank_payout_rejected(operation, disbursement, *, reason: str) -> None:
    """Stripe refused the bank payout before executing it.

    The transferred money is still in the connected account — no ledger movement
    was ever posted for this disbursement — so the correct recovery is another
    *bank payout*, after the destination or the account state is fixed. The
    Transfer is never re-created.
    """

    now = timezone.now()
    with transaction.atomic():
        payout = _locked_payout(operation.attempt.payout_id)
        if not _unanswered(operation, disbursement).update(
            status="failed", failure_code=reason[:64], retry_after=None, last_request_at=now
        ):
            return
        StripeDisbursement.objects.filter(pk=disbursement.pk).update(
            status=StripeDisbursement.Status.FAILED,
            failure_code=reason[:64],
            failed_at=now,
        )
        StripeDisbursementAllocation.objects.filter(
            disbursement=disbursement, active=True
        ).update(active=False, released_reason=reason[:64], released_at=now)
        # The original transfer stands. No timer or balance event may resend
        # the bank instruction until staff have verified the correction.
        payout.block_reason = "bank_payout_rejected"
        payout.failure_code = reason[:64]
        payout.next_action_at = None
        payout.save(update_fields=["block_reason", "failure_code", "next_action_at", "updated_at"])
        _transition(
            payout,
            target="failed",
            reason=f"bank_payout_rejected:{reason}"[:64],
            code="needs_attention",
        )


def _bank_history(events, snapshot):
    """Only the signed history of this payout can date a missed settlement."""
    paid_at = failed_at = None
    previous = ""
    for event in events:
        if not isinstance(event, dict):
            continue
        created = event.get("created")
        data = event.get("data")
        if (
            not event.get("id") or not isinstance(data, dict)
            or event.get("account") != snapshot.account_id
            or event.get("livemode") is not snapshot.livemode
            or type(created) is not int or not 0 < created < 253402300800
        ):
            continue
        obj = data.get("object")
        if (
            not isinstance(obj, dict) or obj.get("object") != "payout"
            or obj.get("id") != snapshot.payout_id
        ):
            continue
        at = datetime.fromtimestamp(created, tz=UTC)
        if event.get("type") == "payout.paid" and obj.get("status") == "paid":
            paid_at = min(paid_at or at, at)
        elif (
            event.get("type") in ("payout.failed", "payout.updated")
            and obj.get("status") == "failed"
            and obj.get("failure_balance_transaction") == snapshot.failure_balance_transaction_id
        ):
            prior = data.get("previous_attributes")
            status = prior.get("status") if isinstance(prior, dict) else None
            if status in ("paid", "in_transit", "pending"):
                if previous and previous != status:
                    return "conflict", None
                previous = status
            failed_at = min(failed_at or at, at)
    # Stripe timestamps have second precision. State settles a tie, never the id.
    if paid_at and (failed_at and failed_at < paid_at or previous in ("pending", "in_transit")):
        return "conflict", None
    if paid_at or previous == "paid":
        return "paid", paid_at or failed_at
    return previous, None


def _failure_history(disbursement, snapshot, gateway):
    if (
        snapshot.status != "failed" or not snapshot.failure_balance_transaction_id
        or disbursement.status not in StripeDisbursement.LIVE_STATUSES
        or disbursement.paid_at or not in_this_environment(disbursement.account)
        or snapshot.account_id != disbursement.account.provider_account_id
    ):
        return "", None
    records = PaymentProviderEvent.objects.filter(
        provider=PaymentProvider.STRIPE, endpoint_scope="connect",
        provider_mode=disbursement.provider_mode, signature_verified=True,
        provider_account_id=snapshot.account_id, object_id=snapshot.payout_id,
        normalized_event__platform=disbursement.account.platform_id,
    ).values_list("payload", flat=True)
    previous, at = _bank_history(records, snapshot)
    if previous or gateway is None:
        return previous, at
    events = gateway.bank_payout_events(account_id=snapshot.account_id)
    return _bank_history(events, snapshot)


def _bank_matches(current, snapshot, operation, allocations):
    from .payout_execution import _operation_metadata, bank_currency

    account = current.account
    return (
        in_this_environment(account)
        and account.platform_id and account.provider_mode == current.provider_mode == operation.provider_mode
        and snapshot.account_id == account.provider_account_id == operation.account_scope
        and snapshot.livemode is (current.provider_mode == "live")
        and snapshot.payout_id.startswith("po_") and len(snapshot.payout_id) <= 255
        and current.provider_payout_id in ("", snapshot.payout_id)
        and operation.provider_object_id in ("", snapshot.payout_id)
        and snapshot.amount_minor == current.amount_minor == operation.amount_minor
        # Euros pay out as transferred; another currency pays what Stripe
        # converted, which `_arrived_minor` fixed when it planned this payout.
        and (current.currency != "EUR"
             or sum(row.amount_eur_cents for row in allocations) == current.amount_minor)
        and snapshot.currency == current.currency == operation.currency == bank_currency(account)
        and snapshot.method == current.method == "standard" and snapshot.automatic is False
        and snapshot.destination and snapshot.destination == current.external_account_id
        and (not current.balance_transaction_id
             or snapshot.balance_transaction_id == current.balance_transaction_id)
        and operation.status in ("committed", "unknown", "accepted")
        and operation.attempt_id in {row.attempt_id for row in allocations}
        and all(
            row.payout.traveler_id == account.traveler_id
            and row.payout.provider_mode == current.provider_mode
            and row.payout.payout_currency == "EUR"
            and row.payout.active_instruction_version_id
            and row.payout.active_instruction_version.stripe_account_id == account.pk
            and row.attempt_id and row.attempt.payout_id == row.payout_id
            and row.attempt.provider_mode == current.provider_mode
            and row.attempt.instruction_version_id == row.payout.active_instruction_version_id
            for row in allocations
        )
        and _operation_metadata(operation, operation.attempt.payout).items() <= snapshot.metadata.items()
    )


def apply_bank_payout_accepted(operation, disbursement, snapshot, *, gateway=None) -> str:
    # A metadata search returns only the reversal id. Fetch it under this account.
    if gateway and snapshot.status == "failed" and not snapshot.failure_balance_transaction_id:
        current = gateway.retrieve_bank_payout(
            account_id=disbursement.account.provider_account_id, payout_id=snapshot.payout_id
        )
        if current.status != "failed" or current.payout_id != snapshot.payout_id:
            return "bank_payout_needs_reconciliation"
        snapshot = current
    return apply_bank_payout_observation(
        disbursement, snapshot, operation=operation, gateway=gateway
    )


def apply_bank_payout_observation(
    disbursement, snapshot, *, observed_at=None, operation=None, gateway=None
) -> str:
    """Converge HTTP, callback and poll results under the same aggregate locks."""
    target = PROVIDER_STATUS.get(snapshot.status)
    if target is None:
        return "unknown_provider_status"
    observed_at = observed_at or timezone.now()
    previous, paid_at = _failure_history(disbursement, snapshot, gateway)
    with transaction.atomic():
        # Lock Deal and Payout before the bank rows, as dispatch does.
        payout_ids = sorted(disbursement.allocations.filter(active=True).values_list("payout_id", flat=True))
        if not payout_ids:
            return "superseded_by_newer_observation"
        for payout_id in payout_ids:
            _locked_payout(payout_id)
        current = StripeDisbursement.objects.select_for_update(no_key=True).get(pk=disbursement.pk)
        allocations = _active_allocations(current)
        if (
            current.status not in StripeDisbursement.LIVE_STATUSES
            or sorted(row.payout_id for row in allocations) != payout_ids
            or (current.status == "paid" and (operation or target != "failed"))
            or (current.status == "in_transit" and target == "pending")
        ):
            return "superseded_by_newer_observation"
        bank = current.operations.select_for_update(no_key=True).get(kind="bank_payout_create")
        if (
            (operation and operation.pk != bank.pk)
            or (not operation and not current.provider_payout_id)
            or not _bank_matches(current, snapshot, bank, allocations)
        ):
            if (
                operation and operation.pk == bank.pk
                and bank.status in ("committed", "unknown") and not bank.provider_object_id
            ):
                # Stripe answered for this operation's own key or metadata and
                # nothing could bind it: recovery would ask forever, unseen. The
                # hold stops it; `unknown` puts it on the staff work list.
                from .payout_execution import open_execution_hold

                open_execution_hold(bank.attempt.payout, reason="bank_payout_binding_mismatch")
                if bank.status == "committed":
                    mark_operation_unknown(
                        bank, reason="bank_payout_binding_mismatch", disbursement=current
                    )
            return "bank_payout_identity_mismatch"
        if current.status == target:
            return "bank_payout_observed"
        if target == "failed" and (
            not snapshot.failure_balance_transaction_id.startswith("txn_")
            or snapshot.failure_balance_transaction_id == current.balance_transaction_id
            or previous == "conflict"
            or (not current.paid_at and not previous)
            or (current.paid_at and previous in ("pending", "in_transit"))
        ):
            # Preserve the verified failure signal without booking an unproven return.
            bank.provider_object_status = snapshot.status
            bank.save(update_fields=["provider_object_status"])
            return "bank_payout_needs_reconciliation"

        first = current.submitted_at is None
        was_paid = current.status == "paid"
        fields = {
            "submitted_at": current.submitted_at or observed_at,
            "status": target,
            "provider_payout_id": snapshot.payout_id,
            "failure_code": snapshot.failure_code[:64],
            "failure_balance_transaction_id": snapshot.failure_balance_transaction_id[:255],
            "last_observed_at": observed_at,
            "observation_generation": current.observation_generation + 1,
        }
        if snapshot.balance_transaction_id:
            fields["balance_transaction_id"] = snapshot.balance_transaction_id[:255]
        if snapshot.arrival_date:
            fields["arrival_estimate"] = datetime.fromtimestamp(
                snapshot.arrival_date, tz=UTC
            )
        note = "bank_payout_observed"

        if target == StripeDisbursement.Status.PAID:
            fields["paid_at"] = current.paid_at or observed_at
            note = "bank_payout_paid"
        elif target == StripeDisbursement.Status.FAILED and (was_paid or previous == "paid"):
            # A genuine late bank return. The paid history is preserved and a
            # compensating entry restores the obligation.
            fields["status"] = StripeDisbursement.Status.RETURNED
            fields["paid_at"] = current.paid_at or paid_at
            fields["returned_at"] = observed_at
            note = "bank_payout_returned"
        elif target in (
            StripeDisbursement.Status.FAILED,
            StripeDisbursement.Status.CANCELED,
        ):
            fields["failed_at"] = observed_at
            note = (
                "bank_payout_failed"
                if target == StripeDisbursement.Status.FAILED
                else "bank_payout_canceled"
            )
        StripeDisbursement.objects.filter(pk=current.pk).update(**fields)
        current.refresh_from_db()

        bank.provider_object_status = snapshot.status
        if first:
            bank.status = "accepted"
            bank.provider_object_id = snapshot.payout_id
            bank.provider_request_id = snapshot.request_id[:255]
            bank.balance_transaction_id = snapshot.balance_transaction_id[:255]
            bank.failure_code = ""
            bank.retry_after = None
            bank.last_request_at = observed_at
            bank.save()
            payout_accounting.record_bank_payout_submitted(
                disbursement=current, allocations=allocations
            )
            for allocation in allocations:
                payout = allocation.payout
                append_event_locked(payout, previous=payout.status, reason="bank_payout_submitted")
        else:
            bank.save(update_fields=["provider_object_status"])
        if not was_paid and current.paid_at:
            payout_accounting.record_bank_payout_paid(
                disbursement=current, allocations=allocations
            )
            if note == "bank_payout_returned":
                # Replay the missed settlement without sending a stale “paid” alert.
                for allocation in allocations:
                    _apply_payout_side(
                        allocation, note="bank_payout_paid", snapshot=snapshot,
                        at=current.paid_at, historical=True,
                    )
        if note == "bank_payout_returned":
            payout_accounting.record_bank_payout_returned(
                disbursement=current, allocations=allocations
            )
        elif note in ("bank_payout_failed", "bank_payout_canceled"):
            payout_accounting.record_bank_payout_failed(
                disbursement=current, allocations=allocations
            )

        if note in ("bank_payout_returned", "bank_payout_failed", "bank_payout_canceled"):
            # The transferred money is back in the connected account, so the
            # allocation is released and a *bank payout only* retry becomes
            # legitimate. The Transfer is untouched and is never re-created.
            StripeDisbursementAllocation.objects.filter(
                disbursement=current, active=True
            ).update(
                active=False,
                released_reason=note[:64],
                released_at=observed_at,
            )

        for allocation in allocations:
            _apply_payout_side(allocation, note=note, snapshot=snapshot, at=observed_at)
    return note


#: Where each reconciled bank-payout fact leaves the local aggregate.
_PAYOUT_TARGET = {
    "bank_payout_paid": "paid",
    "bank_payout_failed": "failed",
    "bank_payout_canceled": "failed",
    "bank_payout_returned": "failed",
}


def _apply_payout_side(allocation, *, note: str, snapshot, at, historical=False) -> None:
    payout = Payout.objects.select_for_update(no_key=True).get(pk=allocation.payout_id)
    target = _PAYOUT_TARGET.get(note)
    if note == "bank_payout_observed" and snapshot.status == "in_transit":
        target = "sent"
    if target is None or payout.status == target:
        # Either the provider said nothing that changes the local state, or a
        # duplicate delivery is re-reporting a fact already recorded. Neither
        # writes a second ledger effect or a second notification.
        return
    attempt = (
        PayoutAttempt.objects.select_for_update(no_key=True).get(pk=allocation.attempt_id)
        if allocation.attempt_id
        else None
    )
    if note == "bank_payout_paid":
        payout.paid_at = payout.paid_at or at
        payout.settled_at = at
        payout.settlement_basis = "stripe_bank_payout"
        payout.provider_payout_id = snapshot.payout_id[:255]
        payout.failure_code = ""
        payout.save(
            update_fields=[
                "paid_at",
                "settled_at",
                "settlement_basis",
                "provider_payout_id",
                "failure_code",
                "updated_at",
            ]
        )
        if attempt is not None:
            attempt.status = PayoutAttempt.Status.SUCCEEDED
            attempt.result_at = at
            attempt.save(update_fields=["status", "result_at"])
        _transition(payout, target="paid", reason="bank_payout_paid", code="" if historical else "paid")
        return
    if note == "bank_payout_observed" and snapshot.status == "in_transit":
        payout.sent_at = payout.sent_at or at
        payout.save(update_fields=["sent_at", "updated_at"])
        if attempt is not None and attempt.status == PayoutAttempt.Status.ACCEPTED:
            attempt.status = PayoutAttempt.Status.SENT
            attempt.save(update_fields=["status"])
        _transition(payout, target="sent", reason="bank_payout_in_transit", code="sent")
        return
    if note in ("bank_payout_failed", "bank_payout_canceled", "bank_payout_returned"):
        payout.failure_code = (snapshot.failure_code or note)[:64]
        # **Not** re-armed for automatic dispatch.
        #
        # A bank payout fails for a reason the platform cannot fix by trying
        # again: a closed account, a wrong holder name, an unusable IBAN. The
        # destination is Stripe's to hold and the Traveler's to correct, so an
        # automatic retry would hammer the provider against the same broken
        # account until someone noticed. The block reason is what stops the
        # worker and the sweeper from picking this up; an operator's audited
        # `Retry bank payout` is what clears it, once the destination has
        # actually been fixed.
        payout.block_reason = (snapshot.failure_code or note)[:64]
        payout.next_action_at = None
        payout.save(
            update_fields=[
                "failure_code",
                "block_reason",
                "next_action_at",
                "updated_at",
            ]
        )
        if attempt is not None:
            # The Transfer's money is back at the connected account, so the
            # attempt returns to `accepted`: the funding transfer stands and
            # only the bank stage has to be retried.
            attempt.status = PayoutAttempt.Status.ACCEPTED
            attempt.failure_code = (snapshot.failure_code or note)[:64]
            attempt.save(update_fields=["status", "failure_code"])
        _transition(
            payout,
            target="failed",
            reason=note,
            code="returned" if note == "bank_payout_returned" else "needs_attention",
        )


# ---------------------------------------------------------------------------
# Polling
# ---------------------------------------------------------------------------


def _bind_transfer_by_metadata(operation, *, gateway) -> str:
    """Read-only search for a transfer whose local operation lost the answer.

    Reconciliation never POSTs: it has no authority to create money. A hit is
    recorded through the same acceptor an HTTP response uses; a miss is left to
    the executor's replay/lookup policy, which knows the operation's age.
    """

    from .payout_execution import transfer_group

    try:
        found = gateway.find_transfer_by_metadata(
            key="shiptrip_operation",
            value=str(operation.public_reference),
            transfer_group=transfer_group(operation.attempt.payout),
        )
    except ProviderUnavailable as exc:
        return f"transfer_unavailable:{exc.code}"
    if found is None:
        return f"transfer_not_found:{operation.status}"
    apply_transfer_accepted(operation, found)
    return "transfer_recovered_by_search"


def _bind_bank_payout_by_metadata(operation, disbursement, *, gateway) -> str:
    """The same read-only search, in the disbursement's own account scope."""

    first = operation.first_request_at or operation.created_at
    try:
        found = gateway.find_bank_payout_by_metadata(
            account_id=disbursement.account.provider_account_id,
            key="shiptrip_operation",
            value=str(operation.public_reference),
            created_gte=int(first.timestamp()) - 60,
        )
    except ProviderUnavailable as exc:
        return f"bank_payout_unavailable:{exc.code}"
    if found is None:
        return f"bank_payout_not_found:{disbursement.status}"
    return apply_bank_payout_accepted(operation, disbursement, found, gateway=gateway)


def settled_bank_allocations(cutoff):
    """Active bank payments confirmed by the cutoff, with no outstanding event."""
    events = PaymentProviderEvent.objects.filter(
        provider="stripe", endpoint_scope="connect", signature_verified=True,
        provider_mode=OuterRef("disbursement__provider_mode"),
        provider_account_id=OuterRef("disbursement__account__provider_account_id"),
        object_id=OuterRef("disbursement__provider_payout_id"),
    ).exclude(processing_result__in=("applied", "ignored"))
    return StripeDisbursementAllocation.objects.filter(
        active=True,
        disbursement__status=StripeDisbursement.Status.PAID,
        disbursement__paid_at__lte=cutoff,
        disbursement__provider_payout_id=F("payout__provider_payout_id"),
        disbursement__operations__kind="bank_payout_create",
        disbursement__operations__status="accepted",
        disbursement__operations__provider_object_status="paid",
    ).filter(~Exists(events))


def reconcile_payout(payout_id: int, *, gateway=None) -> str:
    """Ask the provider what actually happened to every live operation.

    The safety net behind the webhooks. It runs whether or not execution is
    enabled, because turning off new instructions must never stop the system
    finding out what the existing ones did.
    """

    from .mode_safety import require_object_mode

    require_object_mode(Payout.objects.values_list("provider_mode", flat=True).get(pk=payout_id))
    gateway = gateway or get_connect_gateway()
    now = timezone.now()
    notes = []
    operations = (
        PayoutProviderOperation.objects.select_related(
            "attempt__payout", "disbursement__account", "funding_allocation"
        )
        .filter(
            attempt__payout_id=payout_id,
            kind="transfer_create",
            status__in=["accepted", "committed", "unknown"],
        )
        .order_by("sequence")
    )
    for operation in operations:
        if not operation.provider_object_id:
            if operation.status == "unknown" or (
                operation.status == "committed"
                and operation.retry_after is not None
                and operation.retry_after <= now
            ):
                notes.append(_bind_transfer_by_metadata(operation, gateway=gateway))
                continue
            notes.append(f"{operation.kind}_{operation.status}")
            continue
        try:
            snapshot = gateway.retrieve_transfer(operation.provider_object_id)
        except ProviderUnavailable as exc:
            notes.append(f"transfer_unavailable:{exc.code}")
            continue
        notes.append(apply_transfer_observation(operation, snapshot))

    disbursements = (
        StripeDisbursement.objects.select_related("account")
        .filter(
            allocations__payout_id=payout_id,
            status__in=[
                StripeDisbursement.Status.COMMITTED,
                StripeDisbursement.Status.UNKNOWN,
                StripeDisbursement.Status.PENDING,
                StripeDisbursement.Status.IN_TRANSIT,
                StripeDisbursement.Status.PAID,
            ],
        )
        .distinct()
    )
    for disbursement in disbursements:
        if not disbursement.provider_payout_id:
            operation = (
                disbursement.operations.filter(kind="bank_payout_create")
                .order_by("sequence")
                .first()
            )
            if operation is not None and disbursement.status in (
                StripeDisbursement.Status.COMMITTED,
                StripeDisbursement.Status.UNKNOWN,
            ):
                notes.append(
                    _bind_bank_payout_by_metadata(
                        operation, disbursement, gateway=gateway
                    )
                )
                continue
            notes.append(f"disbursement_{disbursement.status}")
            continue
        try:
            snapshot = gateway.retrieve_bank_payout(
                account_id=disbursement.account.provider_account_id,
                payout_id=disbursement.provider_payout_id,
            )
        except ProviderUnavailable as exc:
            notes.append(f"bank_payout_unavailable:{exc.code}")
            continue
        notes.append(apply_bank_payout_observation(disbursement, snapshot, gateway=gateway))
    return ",".join(notes) or "nothing_to_reconcile"


def freeze_reason_for(payout) -> str:
    """A safe machine reason for why this payout is not progressing."""

    hold = active_holds(payout).order_by("pk").first()
    if hold is not None:
        return f"hold_{hold.kind}"
    return payout.block_reason or ""
