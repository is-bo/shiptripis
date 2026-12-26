"""Provider events that bear on whether a Traveler may be paid.

Three families, on two endpoints, all of them read the same way: an event means
*something changed*, never *this is now true*. Every handler here re-reads the
authoritative object from Stripe in the correct account scope before it changes
anything, because a webhook can arrive late, out of order, twice, or — for the
`funds_withdrawn` family — describe a fact that a later event already reversed.

**Platform scope** (`/api/payments/webhooks/stripe`)
    `transfer.*` reconciles ShipTrip's own outgoing money. `refund.*` and
    `charge.dispute.*` are the two ways a Sender's payment can be taken back
    after the fact, which is exactly the money a payout was about to be built
    on. `balance.available` wakes work that was waiting for liquidity.

**Connected scope** (`/api/payments/webhooks/stripe-connect`)
    `payout.*` is the Traveler's bank payout, and it is the only source of the
    word `paid`. Connected `balance.available` wakes a bank payout that was
    waiting for a Transfer's funds to settle.

Nothing here decides an amount, and nothing here pays anybody. A dispute or an
unexplained refund opens a `FinanceHold`; the hold is what stops the next
external instruction, and clearing one hold never clears another.
"""

from __future__ import annotations

import logging
import uuid
from datetime import timedelta

from django.conf import settings
from django.db import transaction
from django.db.models import CharField, Exists, OuterRef, Q, Value
from django.db.models.functions import Concat
from django.utils import timezone

from .models import (
    FinanceHold,
    PaymentAttempt,
    PaymentProviderEvent,
    PaymentRefund,
    Payout,
    ProviderDispute,
    PayoutProviderOperation,
    StripeDisbursement,
    StripePayoutAccount,
)
from .payout_accounts import expected_mode
from .providers.base import ProviderError, ProviderUnavailable, RefundResult
from .providers.stripe_connect import get_connect_gateway

logger = logging.getLogger(__name__)

#: Exactly the platform-scope additions H0 listed. No wildcard, and every entry
#: has a handler below.
PLATFORM_PAYOUT_EVENTS = frozenset(
    {
        "transfer.created",
        "transfer.reversed",
        "balance.available",
        "refund.created",
        "refund.updated",
        "refund.failed",
        "charge.dispute.created",
        "charge.dispute.updated",
        "charge.dispute.closed",
        "charge.dispute.funds_withdrawn",
        "charge.dispute.funds_reinstated",
    }
)

#: Connected-scope additions. `payout.canceled` is spelled with one `l`, which
#: is Stripe's spelling and not a typo to be helpfully corrected.
CONNECT_PAYOUT_EVENTS = frozenset(
    {
        "payout.created",
        "payout.updated",
        "payout.paid",
        "payout.failed",
        "payout.canceled",
    }
)

#: Dispute statuses that mean the money is not coming back to the platform, so
#: the hold must stand.
DISPUTE_OPEN_STATUSES = frozenset(
    {
        "warning_needs_response",
        "warning_under_review",
        "needs_response",
        "under_review",
        "lost",
    }
)


def closed_dispute_hold(closed_by=None) -> Q:
    """A provider-dispute hold whose own dispute has a final outcome.

    With `closed_by`, only one whose signed `charge.dispute.closed` event was
    received by then: the dispute row keeps no closing time. The hold itself
    still stands until it is cleared: by the webhook when the dispute is won,
    otherwise by Finance (`payout_domain.clear_hold`).
    """

    disputes = ProviderDispute.objects.filter(
        provider="stripe", status__in=ProviderDispute.CLOSED_STATUSES
    )
    if closed_by is not None:
        disputes = disputes.filter(
            Exists(
                PaymentProviderEvent.objects.filter(
                    provider="stripe",
                    signature_verified=True,
                    event_type="charge.dispute.closed",
                    object_id=OuterRef("provider_object_id"),
                    received_at__lte=closed_by,
                )
            )
        )
    return Q(
        kind="provider_dispute",
        source_reference__in=disputes.annotate(
            reference=Concat(
                Value("stripe_dispute:"), "provider_object_id", output_field=CharField()
            )
        )
        .values("reference"),
    )


#: Notes left when a dispute or outside refund arrived before we stored the
#: payment's id. Once the payment is stored these events are re-driven.
UNKNOWN_SOURCE_NOTES = ("unknown_refund_source", "unknown_dispute_source")

#: Processing states that mean an inbound reversal event has not finished yet.
UNFINISHED_EVENT_RESULTS = (
    PaymentProviderEvent.ProcessingResult.RECEIVED,
    PaymentProviderEvent.ProcessingResult.PROCESSING,
    PaymentProviderEvent.ProcessingResult.RETRYABLE,
    PaymentProviderEvent.ProcessingResult.FAILED,
)


def _object_id(value: object) -> str:
    if isinstance(value, dict):
        return str(value.get("id") or "")
    return str(value or "")


def _event_payment_ids(payload: dict) -> tuple[str, str]:
    obj = _event_object(payload)
    return _object_id(obj.get("payment_intent")), _object_id(obj.get("charge"))


def _reversal_events_qs():
    return PaymentProviderEvent.objects.filter(
        provider="stripe",
        endpoint_scope="platform",
        signature_verified=True,
    ).filter(
        Q(event_type__startswith="charge.dispute.")
        | Q(event_type__startswith="refund.")
    )


def _dispute_canonical_eur_cents(
    attempt: PaymentAttempt | None, *, amount_minor: int, currency: str
) -> int | None:
    """Euros at stake for a Stripe dispute, or None while unlinked in local currency."""

    if currency == "EUR":
        return amount_minor
    if attempt is None:
        return None
    if attempt.charged_currency == currency and attempt.charged_minor:
        scaled = -(
            -(int(attempt.amount_eur_cents) * amount_minor)
            // int(attempt.charged_minor)
        )
        return min(int(attempt.amount_eur_cents), scaled)
    return int(attempt.amount_eur_cents)


def _event_source(payload: dict) -> PaymentAttempt | None:
    """The stored payment a signed dispute or refund event is about."""

    payment_id, charge_id = _event_payment_ids(payload)
    if not charge_id:
        charge_id = (
            ProviderDispute.objects.filter(
                provider="stripe", provider_object_id=_object_id(_event_object(payload))
            )
            .values_list("source_charge_id", flat=True)
            .first()
            or ""
        )
    return _source_attempt_for(charge_id, payment_id)


def rearm_unlinked_reversal_events(
    *, payment_id: str = "", event_id: int | None = None, limit: int | None = None
) -> int:
    """Process again the early events whose payment is stored by now. Idempotent.

    Called when a payment's id is stored, when an event ends unlinked, and by
    the payout sweep: whichever of the two commits last finds the other.
    """

    from .services import rearm_event_processing

    events = _reversal_events_qs().filter(
        processing_result=PaymentProviderEvent.ProcessingResult.IGNORED,
        processing_note__in=UNKNOWN_SOURCE_NOTES,
    )
    if payment_id:
        events = events.filter(payload__data__object__payment_intent=payment_id)
    if event_id is not None:
        events = events.filter(pk=event_id)
    rearmed = 0
    for event in events.order_by("pk").iterator(chunk_size=100):
        if rearmed == limit:
            break
        if _event_source(event.payload) is None:
            continue
        with transaction.atomic():
            if events.filter(pk=event.pk).update(
                processing_result=PaymentProviderEvent.ProcessingResult.RECEIVED,
                processing_note="",
                next_retry_at=None,
                processed_at=None,
            ):
                rearm_event_processing(event.pk)
                rearmed += 1
    return rearmed


def has_unresolved_reversal_event(payout) -> bool:
    """Whether a signed Stripe dispute or refund notice about this payout's
    payments is still unfinished or unlinked."""

    from .payout_domain import payout_source_attempts

    events = _reversal_events_qs().filter(
        Q(processing_result__in=UNFINISHED_EVENT_RESULTS)
        | Q(
            processing_result=PaymentProviderEvent.ProcessingResult.IGNORED,
            processing_note__in=UNKNOWN_SOURCE_NOTES,
        )
    )
    sources = set()
    for event in events.iterator(chunk_size=100):
        source = _event_source(event.payload)
        sources.update(pk for pk in (event.attempt_id, source and source.pk) if pk)
    return bool(sources) and payout_source_attempts(payout).filter(pk__in=sources).exists()


def _event_object(payload: dict) -> dict:
    data = payload.get("data") if isinstance(payload, dict) else None
    obj = data.get("object") if isinstance(data, dict) else None
    return obj if isinstance(obj, dict) else {}


def _mode_of(payload: dict) -> str:
    livemode = payload.get("livemode")
    return ("live" if livemode else "test") if type(livemode) is bool else "legacy_unknown"


@transaction.atomic
def _wake(kind: str, key: str, payload: dict, *, delay_seconds: int = 0) -> None:
    """Arm a durable job. Redis is an accelerator; this table is the promise."""

    from .operations import _reactivate_completed_job
    from .services import schedule_job

    run_at = timezone.now() + timedelta(seconds=delay_seconds)
    job = schedule_job(
        kind=kind,
        key=key,
        run_at=run_at,
        payload=payload,
        max_attempts=32,
        reactivate_failed=True,
    )
    _reactivate_completed_job(job, run_at=run_at)


# ---------------------------------------------------------------------------
# Platform scope
# ---------------------------------------------------------------------------


def handle_platform_event(record: PaymentProviderEvent) -> str:
    """Apply one platform payout-domain event. Returns a safe machine note."""

    payload = dict(record.payload or {})
    event_type = record.event_type
    if _mode_of(payload) not in (expected_mode(), "legacy_unknown"):
        return "mode_isolated"
    if event_type in ("transfer.created", "transfer.reversed"):
        return _handle_transfer_event(payload)
    if event_type == "balance.available":
        _wake("payout_sweep", "payout_sweep:balance_available", {"scope": "platform"})
        return "platform_balance_available"
    if event_type.startswith("refund."):
        return _handle_refund_event(payload, event_type)
    if event_type.startswith("charge.dispute."):
        return _handle_dispute_event(payload, event_type)
    return "event_not_subscribed"


def _wake_payout_reconcile(payout_id: int) -> None:
    _wake(
        "payout_reconcile",
        f"payout_reconcile:{payout_id}",
        {"payout_id": payout_id},
        delay_seconds=60,
    )


def _operation_reference(obj: dict):
    """The `shiptrip_operation` an event object claims, as a UUID, or None."""

    metadata = obj.get("metadata")
    if not isinstance(metadata, dict):
        return None
    try:
        return uuid.UUID(str(metadata.get("shiptrip_operation") or ""))
    except (TypeError, ValueError):
        return None


def _transfer_operation_named_by(obj: dict):
    reference = _operation_reference(obj)
    if reference is None:
        return None
    return (
        PayoutProviderOperation.objects.select_related(
            "attempt__payout",
            "attempt__instruction_version__stripe_account",
            "funding_allocation",
        )
        .filter(
            public_reference=reference,
            kind="transfer_create",
            provider_mode=expected_mode(),
            provider_object_id="",
        )
        .first()
    )


def _transfer_matches(operation, snapshot) -> bool:
    from .payout_execution import transfer_group

    account = operation.attempt.instruction_version.stripe_account
    return (
        int(snapshot.amount_minor) == int(operation.amount_minor or 0)
        and snapshot.currency == "EUR"
        and snapshot.destination == account.provider_account_id
        and snapshot.transfer_group == transfer_group(operation.attempt.payout)
    )


def _handle_transfer_event(payload: dict) -> str:
    from .payout_execution import open_execution_hold
    from .payout_reconciliation import (
        apply_transfer_accepted,
        apply_transfer_observation,
    )

    obj = _event_object(payload)
    transfer_id = str(obj.get("id") or "")
    if not transfer_id.startswith("tr_"):
        return "transfer_id_missing"
    operation = (
        PayoutProviderOperation.objects.select_related(
            "attempt__payout", "funding_allocation"
        )
        .filter(
            kind="transfer_create",
            provider_object_id=transfer_id,
            provider_mode=expected_mode(),
        )
        .first()
    )
    binding = operation is None
    if binding:
        # The id is unknown here, but the object's metadata may name an
        # operation this server committed and then lost the answer to.
        operation = _transfer_operation_named_by(obj)
    if operation is None:
        # A Transfer this platform did not create through the payout domain.
        # Recorded and classified; nothing outside this server may introduce an
        # external money movement into a Deal.
        logger.warning("finance.unknown_transfer_event transfer=%s", transfer_id)
        return "unknown_transfer"
    try:
        snapshot = get_connect_gateway().retrieve_transfer(transfer_id)
    except ProviderUnavailable:
        _wake_payout_reconcile(operation.attempt.payout_id)
        raise
    except ProviderError:
        return "transfer_retrieve_refused"
    if binding:
        if not _transfer_matches(operation, snapshot):
            open_execution_hold(
                operation.attempt.payout, reason="transfer_binding_mismatch"
            )
            logger.error(
                "finance.transfer_binding_mismatch transfer=%s operation=%s",
                transfer_id,
                operation.public_reference,
            )
            return "transfer_binding_mismatch"
        apply_transfer_accepted(operation, snapshot)
        return "transfer_bound"
    return apply_transfer_observation(operation, snapshot)


def _source_attempt_for(charge_id: str, payment_intent_id: str):
    queryset = PaymentAttempt.objects.select_related("order")
    if charge_id:
        found = queryset.filter(provider="stripe", provider_charge_id=charge_id).first()
        if found is not None:
            return found
    if payment_intent_id:
        return queryset.filter(
            provider="stripe", provider_payment_id=payment_intent_id
        ).first()
    return None


def _open_source_hold(attempt, *, kind: str, reason: str, reference: str, amount=None):
    """Hold the money this charge supports, at the widest correct scope.

    A Deal-scoped hold is preferred where one exists, because `active_holds`
    reaches a payout through its Deal whatever combination of balance, deposit
    and Boost captures ends up funding it. Falling back to the capture itself
    keeps an unbound deposit or Boost payment covered too.
    """

    if attempt is None:
        return None
    deal_id = attempt.order.deal_id
    # The provider object is part of the identity: two disputes on one Deal
    # are two holds, and one of them closing must never clear the other.
    lookup = {
        "kind": kind,
        "reason_code": reason[:64],
        "source_reference": reference[:160],
        "cleared_at": None,
    }
    if deal_id:
        lookup["deal_id"] = deal_id
    else:
        lookup["source_attempt"] = attempt
    hold, created = FinanceHold.objects.get_or_create(
        **lookup,
        defaults={"amount_exposure_eur_cents": amount},
    )
    if not created and amount is not None and hold.amount_exposure_eur_cents != amount:
        FinanceHold.objects.filter(pk=hold.pk).update(
            amount_exposure_eur_cents=amount
        )
        hold.amount_exposure_eur_cents = amount
    if created:
        logger.warning(
            "finance.provider_hold_opened kind=%s reason=%s reference=%s",
            kind,
            reason,
            reference,
        )
    return hold


def _handle_refund_event(payload: dict, event_type: str) -> str:
    obj = _event_object(payload)
    refund_id = str(obj.get("id") or "")
    if not refund_id:
        return "refund_id_missing"
    # The event says something changed; only Stripe's own answer says what.
    # A transport failure stays retryable; a refusal is recorded as ignored.
    try:
        detail = get_connect_gateway().retrieve_refund(refund_id)
    except ProviderUnavailable:
        raise
    except ProviderError:
        return "refund_retrieve_refused"
    metadata_key = str(detail.get("metadata_refund_key") or "")
    known = PaymentRefund.objects.filter(
        provider="stripe", provider_refund_id=refund_id
    ).first()
    if known is None and metadata_key:
        # A create whose answer was lost: the refund exists at Stripe but no
        # local row stored its id yet.
        known = PaymentRefund.objects.filter(
            provider="stripe", idempotency_key=metadata_key
        ).first()
    if known is not None:
        result = RefundResult(
            provider_refund_id=str(detail.get("id") or refund_id),
            succeeded=str(detail.get("status") or "") == "succeeded",
            status=str(detail.get("status") or ""),
            amount_minor=int(detail.get("amount") or 0),
            currency=str(detail.get("currency") or "").upper(),
            payment_intent=str(detail.get("payment_intent") or ""),
            metadata_key=metadata_key,
            charged_minor=detail.get("charged_minor"),
            charged_currency=str(detail.get("charged_currency") or ""),
        )
        from .services import apply_refund_observation

        return f"own_refund_{apply_refund_observation(refund_id=known.pk, result=result)}"[:64]
    attempt = _source_attempt_for(
        str(detail.get("charge") or ""), str(detail.get("payment_intent") or "")
    ) or _event_source(payload)
    if attempt is None:
        return "unknown_refund_source"
    if str(detail.get("status") or "") in ("failed", "canceled"):
        return "external_refund_not_settled"
    _open_source_hold(
        attempt,
        kind="refund",
        reason="external_provider_refund",
        reference=f"stripe_refund:{refund_id}",
        amount=int(detail.get("amount") or 0),
    )
    return "external_refund_held"


def _handle_dispute_event(payload: dict, event_type: str) -> str:
    obj = _event_object(payload)
    dispute_id = str(obj.get("id") or "")
    if not dispute_id:
        return "dispute_id_missing"
    try:
        detail = get_connect_gateway().retrieve_dispute(dispute_id)
    except ProviderUnavailable:
        raise
    except ProviderError:
        return "dispute_retrieve_refused"
    charge_id = str(detail.get("charge") or "")
    attempt = _source_attempt_for(
        charge_id, str(detail.get("payment_intent") or "")
    ) or _event_source(payload)
    status = str(detail.get("status") or "")
    amount = int(detail.get("amount") or 0)
    currency = str(detail.get("currency") or "EUR")[:3].upper()
    canonical_eur = _dispute_canonical_eur_cents(
        attempt, amount_minor=amount, currency=currency
    )
    with transaction.atomic():
        dispute, _ = ProviderDispute.objects.get_or_create(
            provider="stripe",
            platform_id=str(
                getattr(settings, "STRIPE_CONNECT_PLATFORM_ACCOUNT_ID", "") or ""
            ),
            provider_mode=expected_mode(),
            provider_object_id=dispute_id,
            defaults={
                "source_attempt": attempt,
                "source_charge_id": charge_id[:255],
                "amount_minor": amount,
                "currency": currency,
                "canonical_amount_eur_cents": canonical_eur,
                "status": status[:32],
            },
        )
        updates = {
            "status": status[:32],
            "amount_minor": amount,
            "currency": currency,
            "canonical_amount_eur_cents": canonical_eur,
        }
        if event_type == "charge.dispute.funds_withdrawn":
            updates["funds_withdrawn_reference"] = dispute_id[:255]
        if event_type == "charge.dispute.funds_reinstated":
            updates["funds_reinstated_reference"] = dispute_id[:255]
        if attempt is not None and dispute.source_attempt_id is None:
            updates["source_attempt"] = attempt
        if charge_id and not dispute.source_charge_id:
            updates["source_charge_id"] = charge_id[:255]
        ProviderDispute.objects.filter(pk=dispute.pk).update(**updates)

    if attempt is None:
        return "unknown_dispute_source"

    # An event handled late does not hold money the bank already gave back.
    if status in DISPUTE_OPEN_STATUSES or (
        event_type in ("charge.dispute.created", "charge.dispute.funds_withdrawn")
        and status != "won"
    ):
        _open_source_hold(
            attempt,
            kind="provider_dispute",
            reason="charge_dispute_open",
            reference=f"stripe_dispute:{dispute_id}",
            amount=canonical_eur,
        )
        return "provider_dispute_held"
    if event_type == "charge.dispute.closed" and status == "won":
        # Only this dispute's own hold clears, and only on a won outcome.
        # Another hold on the same money — a refund, a ShipTrip dispute, a
        # compliance review — is untouched.
        cleared = FinanceHold.objects.filter(
            kind="provider_dispute",
            source_reference=f"stripe_dispute:{dispute_id}",
            cleared_at__isnull=True,
        ).update(cleared_at=timezone.now())
        if cleared:
            from .payout_domain import wake_held_payouts

            wake_held_payouts()
        return f"provider_dispute_cleared:{cleared}"
    return f"provider_dispute_{status or 'observed'}"[:64]


# ---------------------------------------------------------------------------
# Connected scope
# ---------------------------------------------------------------------------


def _bank_operation_named_by(obj: dict, account):
    reference = _operation_reference(obj)
    if reference is None:
        return None
    return (
        PayoutProviderOperation.objects.select_related(
            "attempt__payout", "disbursement__account"
        )
        .filter(
            public_reference=reference,
            kind="bank_payout_create",
            provider_mode=expected_mode(),
            provider_object_id="",
            disbursement__account=account,
            disbursement__provider_payout_id="",
        )
        .first()
    )


def _payout_status_behind(payload, snapshot):
    """An event can lead the read replica. Ask again before acknowledging it."""
    status = _event_object(payload).get("status")
    if payload.get("type") == "payout.failed" or status == "failed":
        return snapshot.status != "failed"
    if payload.get("type") == "payout.paid" or status == "paid":
        return snapshot.status not in ("paid", "failed")
    return status == "in_transit" and snapshot.status == "pending"


def handle_connect_payout_event(payload: dict, account_id: str) -> str:
    """Reconcile one connected-account bank payout from its own scope."""

    from .payout_reconciliation import apply_bank_payout_observation

    obj = _event_object(payload)
    provider_payout_id = str(obj.get("id") or "")
    if obj.get("object") != "payout" or not provider_payout_id.startswith("po_"):
        return "payout_id_missing"
    if payload.get("account", account_id) != account_id or (
        "livemode" in payload and _mode_of(payload) != expected_mode()
    ):
        return "bank_payout_identity_mismatch"
    account = StripePayoutAccount.objects.filter(
        provider_account_id=account_id,
        provider_mode=expected_mode(),
        platform_id=str(
            getattr(settings, "STRIPE_CONNECT_PLATFORM_ACCOUNT_ID", "") or ""
        ),
    ).first()
    if account is None:
        return "unknown_connected_account"
    existing = StripeDisbursement.objects.filter(
        account=account, provider_payout_id=provider_payout_id, provider_mode=expected_mode()
    )
    gateway = get_connect_gateway()
    try:
        for _ in range(2):
            snapshot = gateway.retrieve_bank_payout(
                account_id=account_id, payout_id=provider_payout_id
            )
            if (
                snapshot.payout_id != provider_payout_id or snapshot.account_id != account_id
                or snapshot.livemode is not (account.provider_mode == "live")
            ):
                return "bank_payout_identity_mismatch"
            if not _payout_status_behind(payload, snapshot):
                break
        else:
            raise ProviderUnavailable("The bank payout read still trails its signed event.")
    except ProviderUnavailable:
        disbursement = existing.first()
        # The provider is the authority and could not be read. Answer Stripe
        # with a retry rather than classifying on a guess; wake reconciliation
        # for the payouts this disbursement belongs to so it does not wait.
        if disbursement is not None:
            for payout_id in disbursement.allocations.values_list(
                "payout_id", flat=True
            ).distinct():
                _wake_payout_reconcile(payout_id)
        raise
    except ProviderError:
        return "payout_retrieve_refused"
    # The HTTP completion may have bound this id during the provider read.
    operation = _bank_operation_named_by(obj, account)
    disbursement = existing.first()
    if disbursement is not None:
        operation = None
    elif operation is not None:
        disbursement = operation.disbursement
    else:
        if snapshot.automatic:
            # Stripe's own schedule created this. The account is supposed to be
            # on `manual`, so something changed the schedule underneath the
            # application's accounting.
            reason = "unexpected_automatic_payout"
        else:
            reason = "unexpected_dashboard_payout"
        payout_currency_code = str(snapshot.currency or "").upper()[:3]
        payout_amount_minor = int(snapshot.amount_minor)
        FinanceHold.objects.get_or_create(
            account=account,
            kind="compliance",
            reason_code=reason,
            cleared_at=None,
            defaults={
                "source_reference": f"stripe_payout:{provider_payout_id}"[:160],
                "amount_exposure_eur_cents": (
                    payout_amount_minor if payout_currency_code == "EUR" else None
                ),
                "provider_amount_minor": payout_amount_minor,
                "provider_currency": payout_currency_code or None,
            },
        )
        logger.error(
            "finance.unexpected_connected_payout account=%s reason=%s",
            account.provider_account_id,
            reason,
        )
        _wake(
            "payout_account_refresh",
            f"payout_account_refresh:{account.pk}",
            {"account_id": account.pk},
        )
        return reason
    outcome = apply_bank_payout_observation(
        disbursement, snapshot, operation=operation, gateway=gateway
    )
    if outcome == "bank_payout_needs_reconciliation":
        for payout_id in disbursement.allocations.values_list("payout_id", flat=True):
            _wake_payout_reconcile(payout_id)
        raise ProviderUnavailable("Bank payout reversal evidence is incomplete.")
    return outcome


def handle_connect_balance_available(account_id: str) -> str:
    """Transferred funds settled. Wake every bank payout waiting on them."""

    account = StripePayoutAccount.objects.filter(
        provider_account_id=account_id, provider_mode=expected_mode()
    ).first()
    if account is None:
        return "unknown_connected_account"
    payout_ids = list(
        Payout.objects.filter(
            active_instruction_version__stripe_account=account,
            status__in=["processing", "sent", "scheduled", "eligible", "failed"],
        )
        .order_by("pk")
        .values_list("pk", flat=True)[:50]
    )
    for payout_id in payout_ids:
        _wake("payout_execute", f"payout_execute:{payout_id}", {"payout_id": payout_id})
    return f"connected_balance_available:{len(payout_ids)}"
