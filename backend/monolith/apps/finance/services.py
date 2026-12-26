"""Domain services for V1 money.

Every state change to a `PaymentOrder`, `PaymentAttempt`, `PaymentRefund` or
`Payout` happens through a function in this module. Views do not mutate
financial rows, provider adapters do not mutate financial rows, and webhook
handlers reconcile through `apply_provider_event` rather than writing anything
directly.

Three properties this module is built to hold:

**The server decides every amount.** A client supplies a provider choice and
nothing else. Deposits, balances, credits, conversions and refunds are all
computed here from versioned policy.

**Money is recomputed, not incremented.** `_recompute_order_money` derives an
order's captured and refunded totals by summing its own attempts and refunds.
A replayed webhook therefore converges on the same numbers instead of adding a
second time, and a partially-applied crash self-heals on the next event.

**A redirect is never authority.** The only inputs that move an order forward
are a signature-verified provider event and a provider-polled reconciliation.

Lock order
----------
Cross-domain transitions use the complete canonical order documented in
``apps.core.financial_locks``: request/negotiation rows, journey rows, Deal and
allocations, then PaymentOrder, PaymentAttempt, provider event/refund/payout,
ledger and finally ScheduledJob. Event/job claims commit before entering that
graph. Finance-only operations may start at PaymentOrder because they never
acquire an earlier domain row afterwards.
"""

from __future__ import annotations

import hashlib
import json
import logging
import secrets
from dataclasses import asdict, dataclass, replace
from datetime import datetime, timedelta
from decimal import Decimal
from uuid import UUID

from django.conf import settings
from django.contrib.auth import get_user_model
from django.core import signing
from django.db import IntegrityError, transaction
from django.db.models import CharField, Exists, OuterRef, Q, Sum, Value
from django.db.models.functions import Cast, Concat
from django.utils import timezone
from django.utils.crypto import salted_hmac

from apps.core import channels, redis_bus
from apps.core.event_resources import payment_resources
from apps.core.business_settings import (
    NoActiveBusinessSettings,
    calculate_offer_economics,
    get_active_business_settings,
)
from apps.core.models import BusinessSettingsVersion
from apps.core.financial_locks import lock_payment_order_aggregate
from apps.deals.models import Deal
from apps.parcels.models import DeliveryRequest, ParcelRequest

from . import ledger
from .local_currency import LOCAL_CURRENCIES, charged_fields
from .money import (
    CURRENCY_EXPONENTS,
    convert_eur_cents,
    format_minor,
    format_rate,
    require_positive_cents,
)
from .models import (
    CREDITABLE_POSTING_STATUSES,
    HELD_PAYMENT,
    LIVE_CHECKOUT,
    OUTSTANDING,
    PAID_AFTER_DISPOSITION,
    FinanceHold,
    GuestPaymentLink,
    LedgerAccount,
    LedgerTransaction,
    PaymentAttempt,
    PaymentOrder,
    PaymentProvider,
    PaymentProviderEvent,
    PaymentRefund,
    Payout,
    ScheduledJob,
)
from .policy import InvalidPaymentPolicy, Phase3Policy, phase3_policy
from .payout_snapshots import (
    FundingRoute,
    applied_sources,
    create_snapshot,
    order_methods,
    preflight,
    source_matches,
)
from .providers import (
    CHECKOUT_CLOSED,
    CHECKOUT_COLLECTED,
    CheckoutRequest,
    ProviderCheckoutRejected,
    ProviderConfigurationInvalid,
    ProviderDisabled,
    ProviderError,
    ProviderEvent,
    ProviderNotConfigured,
    ProviderUnavailable,
    RefundNotSupported,
    RefundRequest,
    RefundResult,
    available_providers,
    get_gateway,
    resolve_gateway_for_checkout,
)

logger = logging.getLogger(__name__)

GUEST_TOKEN_BYTES = 32

#: After this many failed provider attempts a refund stops being an automatic
#: retry and becomes an operator obligation. The retries continue — the flag is
#: additive — but the row now appears in the manual queue instead of only in a
#: failed ScheduledJob an operator has to think to look at.
REFUND_MANUAL_ESCALATION_ATTEMPTS = 8

#: How long the request that creates an attempt, or claims it to recover it,
#: owns it (`PaymentAttempt.opening_until`). That request's provider call makes
#: no retry and times out within seconds, so one that has stored nothing by
#: then has died, and another request may recover or abandon the attempt (G1).
CHECKOUT_OPENING_WINDOW = timedelta(minutes=2)

#: Rails whose checkout create is idempotent on our key: repeating an
#: attempt's frozen request returns the checkout a request that died before
#: storing it had opened, not a second one (G1).
RECOVERABLE_CHECKOUT_PROVIDERS = frozenset({"mock", "stripe"})

#: How long after its creation an attempt with no checkout stored is still
#: recovered rather than abandoned. A provider replays a failed first answer
#: for the same key, so past this a recovery would keep failing. Abandoning is
#: always safe: no checkout was stored, so its URL never left the server (G1).
CHECKOUT_RECOVERY_LIMIT = timedelta(minutes=10)

#: Locked looks `start_checkout` may take at the order's checkouts, with a
#: provider call between two of them: recover one, close one, replace it (G1).
CHECKOUT_ROUNDS = 3

#: Failed runs an attempt's expiry or settle job makes before it is logged at
#: error level for a human. With the capped backoff this spans about six days.
#: An outstanding attempt is never left without a settle job: the job loop
#: arms it again (`arm_outstanding_attempts`) (G1).
CHECKOUT_JOB_ATTEMPTS = 32
EVENT_JOB_ATTEMPTS = 32

#: How often a payment settling at its provider (a delayed method) is read
#: again until its outcome is known (G1).
CHECKOUT_SETTLING_POLL = timedelta(hours=1)

#: How soon a checkout its provider would not close, because a payment was
#: being made through it, is read again (G1).
CHECKOUT_COLLECTING_POLL = timedelta(minutes=5)

#: Outcomes after which a provider takes no further payment through a
#: checkout: it was paid, its payment failed, or it expired or was cancelled
#: (G1).
FINAL_CHECKOUT_OUTCOMES = frozenset({"succeeded", "failed", "expired", "cancelled"})

#: What `settle_checkout` answers while a checkout may still take a payment:
#: open and still wanted, settling a payment, or refusing to close because one
#: is being made. Anything else it answers means the checkout is final (G1).
LIVE_CHECKOUT_NOTES = frozenset(
    {"checkout_open", "checkout_settling", "checkout_collecting"}
)

#: Errors after which a recovery keeps the attempt's key and is tried again:
#: the provider may still hold the checkout it opened, so none of them proves
#: that checkout does not exist (G1).
RECOVERY_RETRYABLE_ERRORS = (
    ProviderUnavailable,
    ProviderNotConfigured,
    ProviderConfigurationInvalid,
)


# --- errors ------------------------------------------------------------------


class FinanceError(RuntimeError):
    """Base for every V1 financial failure. `code` is the machine contract."""

    code = "finance_error"

    def details(self) -> dict:
        return {}


class FundingRefused(FinanceError):
    def __init__(self, code, message):
        super().__init__(message)
        self.code = code


class NotAuthorized(FinanceError):
    code = "not_authorized"


class OrderNotCollectable(FinanceError):
    code = "order_not_collectable"

    def __init__(self, message: str, *, order_status: str = "", reason: str = ""):
        super().__init__(message)
        self.order_status = order_status
        self.reason = reason

    def details(self) -> dict:
        details = {"order_status": self.order_status} if self.order_status else {}
        if self.reason:
            details["reason"] = self.reason
        return details


class NothingOutstanding(FinanceError):
    code = "nothing_outstanding"


class PostingPaymentMissing(FinanceError):
    """The request has no paid posting payment whose price can be offered."""

    code = "posting_payment_missing"


class GuestLinkInvalid(FinanceError):
    code = "guest_link_invalid"


class GuestCheckoutInProgress(FinanceError):
    """The current link already has a payer partway through a checkout."""

    code = "guest_checkout_in_progress"


class CheckoutInProgress(FinanceError):
    """A payment for this order is already under way. Retryable (G1).

    Either a checkout is still being opened, or the open one could not be
    confirmed closed at its provider. A second checkout is never opened
    beside one that may still collect.
    """

    code = "checkout_in_progress"


class PaymentUnderReview(FinanceError):
    """A payment for this order is being checked: do not pay again (G1).

    Its provider reported a payment that is held until it is accounted for
    (`HELD_PAYMENT`), so the order opens and hands out no checkout meanwhile.
    """

    code = "payment_under_review"


class RefundNotPermitted(FinanceError):
    code = "refund_not_permitted"


class RefundAppliedToDeal(RefundNotPermitted):
    code = "refund_applied_to_deal"


class SettlementAmountMismatch(RefundNotPermitted):
    code = "settled_amount_mismatch"


class RefundExceedsCapture(FinanceError):
    code = "refund_exceeds_capture"

    def __init__(
        self,
        message: str,
        *,
        captured: int,
        already_refunded: int,
        reserved_for_payout: int = 0,
    ):
        super().__init__(message)
        self.captured = captured
        self.already_refunded = already_refunded
        self.reserved_for_payout = reserved_for_payout

    def details(self) -> dict:
        detail = {
            "captured_eur_cents": self.captured,
            "already_refunded_eur_cents": self.already_refunded,
        }
        if self.reserved_for_payout:
            detail["reserved_for_payout_eur_cents"] = self.reserved_for_payout
        return detail


class PayoutNotReleasable(FinanceError):
    """Phase 3 has no path to release traveler money. Phase 4 owns the gate."""

    code = "payout_not_releasable"

    def __init__(self, message: str, *, payout_status: str = ""):
        super().__init__(message)
        self.payout_status = payout_status

    def details(self) -> dict:
        return {"payout_status": self.payout_status} if self.payout_status else {}


# --- results -----------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class CheckoutSession:
    attempt: PaymentAttempt
    created: bool


@dataclass(frozen=True, slots=True)
class EventOutcome:
    handled: bool
    duplicate: bool
    note: str


# --- helpers -----------------------------------------------------------------


def _publish(channel: str, payload: dict, *, targets: list[int]) -> None:
    redis_bus.publish_after_commit(channel, payload, targets=targets)


def _enqueue_payment_failed_email(
    *, attempt: PaymentAttempt, order: PaymentOrder
) -> None:
    """Arm mail only for a real terminal failure, never expiry/cancellation."""

    if attempt.status != PaymentAttempt.Status.FAILED:
        return
    from apps.notifications.models import OutboundMessage
    from apps.notifications.outbox import enqueue_message

    context = {
        "payment_reference": str(order.public_reference),
        "amount_eur_cents": int(attempt.amount_eur_cents),
        "currency": "EUR",
        "status": "failed",
    }
    enqueue_message(
        kind=OutboundMessage.Kind.PAYMENT_FAILED,
        key=f"payment_failed:attempt:{attempt.pk}:owner",
        to_email=order.owner.email,
        recipient_user_id=order.owner_id,
        deal_id=order.deal_id,
        # The tracking number is the owner's; the guest copy below never has it.
        context={**context, "tracking_number": order.tracking_number},
    )
    if attempt.guest_link_id and attempt.guest_email:
        enqueue_message(
            kind=OutboundMessage.Kind.GUEST_PAYMENT,
            key=f"guest_payment:attempt:{attempt.pk}:failed",
            to_email=attempt.guest_email,
            language=attempt.guest_link.communication_language,
            context=context,
        )


def _cancel_payment_failed_emails(*, attempt: PaymentAttempt) -> None:
    """Withdraw retry notices when a provider later proves the payment succeeded."""

    from apps.notifications.outbox import cancel_message

    cancel_message(
        key=f"payment_failed:attempt:{attempt.pk}:owner",
        reason="superseded by authoritative payment success",
    )
    cancel_message(
        key=f"guest_payment:attempt:{attempt.pk}:failed",
        reason="superseded by authoritative payment success",
    )


def _enqueue_guest_payment_receipt(
    *, attempt: PaymentAttempt, order: PaymentOrder
) -> None:
    """Give a guest payer a minimal receipt without making them a Deal party."""

    if not attempt.guest_link_id or not attempt.guest_email:
        return
    from apps.notifications.models import OutboundMessage
    from apps.notifications.outbox import enqueue_message

    enqueue_message(
        kind=OutboundMessage.Kind.GUEST_PAYMENT,
        key=f"guest_payment:attempt:{attempt.pk}:succeeded",
        to_email=attempt.guest_email,
        language=attempt.guest_link.communication_language,
        context={
            "payment_reference": str(order.public_reference),
            "amount_eur_cents": int(attempt.amount_eur_cents),
            "currency": "EUR",
            **charged_fields(attempt),
            "status": "succeeded",
        },
    )


def _enqueue_refund_status_email(*, refund: PaymentRefund, status: str) -> None:
    """Notify the account owner and, when applicable, the actual guest payer."""

    from apps.notifications.models import OutboundMessage
    from apps.notifications.outbox import enqueue_message

    order = refund.order
    attempt = refund.attempt
    context = {
        "payment_reference": str(order.public_reference),
        "amount_eur_cents": int(refund.amount_eur_cents),
        "currency": "EUR",
        "status": status,
    }
    enqueue_message(
        kind=OutboundMessage.Kind.REFUND_STATUS,
        key=f"refund_status:refund:{refund.pk}:{status}:owner",
        to_email=order.owner.email,
        recipient_user_id=order.owner_id,
        deal_id=order.deal_id,
        # The tracking number is the owner's; the guest copy below never has it.
        # The guest's own currency is the guest's: it says where they are.
        context={
            **context,
            **({} if attempt.guest_link_id else charged_fields(refund)),
            "tracking_number": order.tracking_number,
        },
    )
    if attempt.guest_link_id and attempt.guest_email:
        enqueue_message(
            kind=OutboundMessage.Kind.REFUND_STATUS,
            key=f"refund_status:refund:{refund.pk}:{status}:guest",
            to_email=attempt.guest_email,
            language=attempt.guest_link.communication_language,
            context={**context, **charged_fields(refund)},
        )


def hash_guest_token(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


#: Domain separation for the guest-token derivation. Changing it retires every
#: link's recoverability (not the links themselves, which resolve by hash).
_GUEST_TOKEN_KEY_SALT = "shiptrip.finance.guest_payment_link.token"


def derive_guest_token(seed: str) -> str:
    """The bearer token for a link, from its stored seed and the app key.

    HMAC-SHA256 keyed by the application secret, so the stored seed alone is
    worthless: reconstructing a working link needs the database *and* the
    deployment's key. The output is the same 256 bits a random token carried.
    """

    from base64 import urlsafe_b64encode

    digest = salted_hmac(_GUEST_TOKEN_KEY_SALT, seed, algorithm="sha256").digest()
    return urlsafe_b64encode(digest).rstrip(b"=").decode("ascii")


def recover_guest_token(link: GuestPaymentLink) -> str | None:
    """The owner's token for an existing link, or None if it cannot be shown.

    None for a link issued before seeds existed, and for one whose key has
    since rotated -- the re-derived token is checked against the stored hash,
    so a changed key can never hand the owner a link that does not work.
    """

    if not link.token_seed:
        return None
    token = derive_guest_token(link.token_seed)
    if not secrets.compare_digest(hash_guest_token(token), link.token_hash):
        return None
    return token


def _order_for_update(order_id: int) -> PaymentOrder:
    return PaymentOrder.objects.select_for_update(no_key=True).get(pk=order_id)


def _recompute_order_money(order: PaymentOrder, *, at: datetime | None = None) -> None:
    """Derive an order's money columns from its own attempts and refunds.

    Deliberately a recomputation, not an increment. A duplicate provider event
    that reaches this point converges on the same totals, and a crash between
    two writes heals on the next event rather than leaving a permanent drift.

    Attempts and refunds flagged `is_unapplied` are excluded: that money is real
    but was never applied to this obligation (the order was already covered or
    cancelled when it landed), so it is carried on the attempt row and in the
    ledger and refunded separately.
    """

    at = at or timezone.now()
    paid = int(
        PaymentAttempt.objects.filter(
            order=order,
            status=PaymentAttempt.Status.SUCCEEDED,
            is_unapplied=False,
        ).aggregate(total=Sum("amount_eur_cents"))["total"]
        or 0
    )
    refunded = int(
        PaymentRefund.objects.filter(
            order=order,
            status=PaymentRefund.Status.SUCCEEDED,
            attempt__is_unapplied=False,
        ).aggregate(total=Sum("amount_eur_cents"))["total"]
        or 0
    )
    has_pending_refund = PaymentRefund.objects.filter(
        order=order,
        status__in=(
            PaymentRefund.Status.PENDING,
            PaymentRefund.Status.PROCESSING,
        ),
        attempt__is_unapplied=False,
    ).exists()

    order.paid_eur_cents = paid
    order.refunded_eur_cents = min(refunded, paid)

    covered = int(order.credited_eur_cents) + paid >= int(order.amount_eur_cents)
    if order.cancelled_at is not None:
        status = PaymentOrder.Status.CANCELLED
    elif paid > 0 and refunded >= paid:
        status = PaymentOrder.Status.REFUNDED
    elif refunded > 0:
        status = PaymentOrder.Status.PARTIALLY_REFUNDED
    elif has_pending_refund:
        status = PaymentOrder.Status.REFUND_PENDING
    elif covered:
        status = PaymentOrder.Status.PAID
    elif paid > 0 or int(order.credited_eur_cents) > 0:
        status = PaymentOrder.Status.PARTIALLY_PAID
    else:
        status = PaymentOrder.Status.PENDING

    order.status = status
    if status == PaymentOrder.Status.PAID and order.paid_at is None:
        order.paid_at = at
    order.save(
        update_fields=[
            "paid_eur_cents",
            "refunded_eur_cents",
            "status",
            "paid_at",
            "updated_at",
        ]
    )


def _public_base_url() -> str:
    base = getattr(settings, "PAYMENTS_PUBLIC_BASE_URL", "")
    if not base:
        raise ProviderNotConfigured(
            "PAYMENTS_PUBLIC_BASE_URL must be configured to create a checkout."
        )
    return base.rstrip("/")


def _checkout_urls(order: PaymentOrder, provider: str) -> tuple[str, str, str]:
    base = _public_base_url()
    reference = str(order.public_reference)
    return (
        f"{base}/pay/{reference}/return?result=success",
        f"{base}/pay/{reference}/return?result=failure",
        f"{base}/api/payments/webhooks/{provider}",
    )


# --- posting deposit ---------------------------------------------------------


@transaction.atomic
def ensure_posting_deposit_order(*, delivery_request: DeliveryRequest, price) -> PaymentOrder:
    """Create, or return, the request's posting payment order. Idempotent.

    Since the fixed price (FP, 2026-12-17) the "posting deposit" is the full
    amount: the traveler's fixed reward plus Wassla's fee, paid before the
    request is published. `price` is the `PostingPriceQuote` the request was
    created with, so the amount charged and the price shown are one computation;
    it is frozen on the order and every later offer is checked against it.

    The partial unique index guarantees at most one live posting order per
    request, so a retried creation returns the existing row.
    """

    if int(price.traveler_reward_eur_cents) != int(
        delivery_request.traveler_reward_eur_cents or 0
    ):
        raise PostingPaymentMissing("The request's price does not match its quote.")
    existing = (
        PaymentOrder.objects.select_for_update(no_key=True)
        .filter(
            delivery_request_id=delivery_request.pk,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        )
        .exclude(status=PaymentOrder.Status.CANCELLED)
        .first()
    )
    if existing is not None:
        return existing
    settings_version = BusinessSettingsVersion.objects.get(
        version=price.business_settings_version
    )
    policy = Phase3Policy.from_settings(settings_version)
    snapshot = policy.snapshot()
    snapshot["posting_price"] = price.as_dict()
    return PaymentOrder.objects.create(
        owner_id=delivery_request.sender_id,
        purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        amount_eur_cents=price.sender_total_eur_cents,
        delivery_request_id=delivery_request.pk,
        business_settings_version=settings_version,
        terms_snapshot=snapshot,
    )


def posting_price_payload(order: PaymentOrder) -> dict:
    """The fixed price frozen on a posting order, split included: not for a party."""

    return dict((order.terms_snapshot or {}).get("posting_price") or {})


def posting_settings_version(delivery_request: DeliveryRequest) -> BusinessSettingsVersion:
    """The settings the request's fixed price was computed with; unpaid, today's."""

    return (
        BusinessSettingsVersion.objects.filter(
            payment_orders__delivery_request_id=delivery_request.pk,
            payment_orders__purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            payment_orders__status__in=CREDITABLE_POSTING_STATUSES,
        ).first()
        or get_active_business_settings()
    )


def posting_payment_economics(delivery_request: DeliveryRequest) -> dict:
    """The offer economics of a request: exactly what its sender paid for.

    Recomputed from the posting order's own settings revision, never the active
    one, and checked against the amount the order charged. A later commission
    change therefore cannot make an offer, or the deal it becomes, differ by a
    cent from the payment that funds it.
    """

    order = (
        PaymentOrder.objects.filter(
            delivery_request_id=delivery_request.pk,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            status__in=CREDITABLE_POSTING_STATUSES,
        )
        .select_related("business_settings_version")
        .first()
    )
    reward = int(delivery_request.traveler_reward_eur_cents or 0)
    if order is None or reward <= 0:
        raise PostingPaymentMissing("This parcel has no paid posting payment.")
    economics = calculate_offer_economics(reward, order.business_settings_version)
    if int(economics["sender_total_minor"]) != int(order.amount_eur_cents):
        raise PostingPaymentMissing(
            "The posting payment does not match the parcel's price."
        )
    return economics


def publish_paid_request(request: ParcelRequest, order: PaymentOrder) -> bool:
    """Open a fully paid request, alert travelers and announce it once.

    Called by the ordinary capture path for an unflagged request and by an
    approval decision for a flagged request, with the paid posting order that
    opens it. A request still pending approval, already moved on, or rejected
    is never published.
    """

    base = getattr(request, "parcelrequest_ptr", request)
    if request.status == ParcelRequest.Status.AWAITING_DEPOSIT:
        if request.requires_approval:
            return False
    elif request.status == ParcelRequest.Status.PENDING_APPROVAL:
        if not request.requires_approval:
            return False
    else:
        return False
    if (
        order.purpose != PaymentOrder.Purpose.POSTING_DEPOSIT
        or order.delivery_request_id != base.pk
        or order.owner_id != base.sender_id
        or order.status != PaymentOrder.Status.PAID
        or order.outstanding_eur_cents != 0
    ):
        return False
    base.status = ParcelRequest.Status.OPEN
    base.save(update_fields=["status", "updated_at"])
    if request is not base:
        request.status = ParcelRequest.Status.OPEN
    from apps.discovery.alerts import schedule_route_alerts

    schedule_route_alerts(request_id=base.pk)
    _publish(
        channels.PARCEL_CREATED,
        {
            "parcel_id": base.pk,
            "sender_id": base.sender_id,
            "status": ParcelRequest.Status.OPEN,
            "reason": "posting_deposit_paid",
        },
        targets=[base.sender_id],
    )
    return True


def _publish_request_after_deposit(
    request_row: DeliveryRequest, order: PaymentOrder
) -> None:
    """After a paid posting payment: arm expiry, then publish or await approval.

    Publication is the *effect* of a paid posting payment, never a client
    assertion. The deadline job is armed in the same transaction for either
    outcome, so a request can never wait for a traveler or for staff approval
    without its expiry obligation (the sender's extend-or-refund choice, then
    the automatic full refund) also existing in the database. A flagged
    request waits in pending_approval instead of opening.
    """

    if request_row.status != ParcelRequest.Status.AWAITING_DEPOSIT:
        return
    from apps.parcels.approval import pin_approval

    pin_approval(request_row)
    base = request_row.parcelrequest_ptr
    if request_row.deadline_at is not None:
        schedule_job(
            kind=ScheduledJob.Kind.DEPOSIT_EXPIRY_REFUND,
            key=f"deposit_expiry_refund:request:{base.pk}",
            run_at=request_row.deadline_at,
            payload={"delivery_request_id": base.pk},
        )
    if request_row.requires_approval:
        base.status = ParcelRequest.Status.PENDING_APPROVAL
        base.save(update_fields=["status", "updated_at"])
        request_row.status = ParcelRequest.Status.PENDING_APPROVAL
        return
    publish_paid_request(request_row, order)


# --- deal balance ------------------------------------------------------------


@transaction.atomic
def create_deal_balance_order(
    *,
    deal: Deal,
    sender_total_eur_cents: int,
    policy: Phase3Policy,
) -> PaymentOrder:
    """Create the accepted Deal's balance obligation and apply any deposit.

    Called inside the acceptance transaction, so the obligation and the Deal
    come into existence together. The deposit credit is applied here and can
    only be applied here: `credit_source` is a one-to-one link, so a second
    attempt to spend the same deposit fails on the unique index rather than
    discounting the balance twice.

    The posting payment and verified increases are credited once. Any staff
    refund of the posting payment can leave a shortfall.
    """

    sender_total_eur_cents = require_positive_cents(
        sender_total_eur_cents, name="sender_total_eur_cents"
    )
    order = PaymentOrder.objects.create(
        owner_id=deal.sender_id,
        purpose=PaymentOrder.Purpose.DEAL_BALANCE,
        amount_eur_cents=sender_total_eur_cents,
        deal_id=deal.pk,
        delivery_request_id=deal.delivery_request_id,
        business_settings_version=policy.settings_version,
        terms_snapshot=policy.snapshot(),
    )
    credited = apply_posting_deposit_credit(order=order, deal=deal)
    if not credited and deal.terms.boost_amount_minor:
        raise FundingRefused("funding_route_unavailable", "Paid Boost credit is required.")
    from apps.boosts.services import close_pending_boost

    close_pending_boost(deal.delivery_request)
    return order


@transaction.atomic
def apply_posting_deposit_credit(*, order: PaymentOrder, deal: Deal) -> int:
    """Credit an eligible paid posting deposit into a deal balance. Idempotent.

    Atomic in its own right rather than relying on an ambient transaction: it
    takes a row lock on the deposit order, and a service that quietly requires
    its caller to have opened a transaction is a trap for the next caller. When
    it is invoked from inside acceptance the decorator is a savepoint, which is
    also what lets the `IntegrityError` below be caught without poisoning the
    surrounding transaction.
    """

    if order.purpose != PaymentOrder.Purpose.DEAL_BALANCE:
        return 0
    if order.credit_source_id is not None:
        return int(order.credited_eur_cents)

    # "Not already credited anywhere" is expressed as a subquery rather than
    # `credited_into__isnull=True`: the reverse one-to-one lookup forces a LEFT
    # OUTER JOIN, and PostgreSQL refuses `FOR UPDATE` on the nullable side of an
    # outer join. The lock has to hold here, so the join has to go.
    already_credited = PaymentOrder.objects.filter(credit_source__isnull=False).values(
        "credit_source_id"
    )
    deposit = (
        PaymentOrder.objects.select_for_update(no_key=True)
        .filter(
            owner_id=order.owner_id,
            delivery_request_id=order.delivery_request_id,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            status__in=CREDITABLE_POSTING_STATUSES,
        )
        .exclude(pk__in=already_credited)
        .first()
    )
    if deposit is None:
        return 0

    available = uncredited_deposit_cents(deposit, 0)
    if available <= 0:
        return 0
    # Bind only the sender's unclaimed, paid increases. A missing or
    # inconsistent payment must never be charged again as a balance.
    boosts = list(PaymentOrder.objects.select_for_update(no_key=True).filter(
        owner_id=order.owner_id, delivery_request_id=order.delivery_request_id,
        purpose=PaymentOrder.Purpose.BOOST, status=PaymentOrder.Status.PAID,
        deal_id__isnull=True, cancelled_at__isnull=True,
    ).order_by("pk"))
    boost_credit = sum(b.paid_eur_cents for b in boosts)
    terms = deal.terms
    if (
        boost_credit != terms.boost_amount_minor + terms.boost_platform_fee_minor
        or any(b.paid_eur_cents != b.amount_eur_cents for b in boosts)
    ):
        raise FundingRefused("funding_route_unavailable", "The Boost payment does not cover the bonus.")
    if boosts:
        order.terms_snapshot["boost_order_ids"] = [b.pk for b in boosts]
    credit = min(available, int(order.amount_eur_cents) - boost_credit) + boost_credit
    order.credit_source = deposit
    order.credited_eur_cents = credit
    sources = applied_sources(order)
    deposit_attempt = next(
        (attempt for attempt in sources if attempt.order_id == deposit.pk), None
    )
    if deposit_attempt is None:
        raise FundingRefused("funding_route_unavailable", "The posting payment has no verified payment source.")

    # Its bank is taking the money back, or has: it funds no delivery.
    if FinanceHold.objects.filter(source_attempt__in=sources, cleared_at=None).exists():
        raise FundingRefused("funding_route_unavailable", "The parcel's payment is on hold.")

    methods = order_methods(order, lock=True)
    try:
        # FP: the posting payment pays the traveler, so the traveler must be
        # paid in its currency (`payment_currency_not_accepted` otherwise).
        route = preflight(
            order=order, provider=deposit_attempt.provider,
            mode=deposit_attempt.provider_mode, methods=methods, sources=sources,
        )
    except ProviderConfigurationInvalid as exc:
        raise FundingRefused("funding_route_unavailable", "The posting payment is from another payment environment.") from exc

    try:
        with transaction.atomic():
            order.save(
                update_fields=["credit_source", "credited_eur_cents", "terms_snapshot", "updated_at"]
            )
    except IntegrityError:
        # Another acceptance claimed the same deposit first. Re-read and take
        # whatever the winner left us: no credit for this order.
        order.refresh_from_db()
        return int(order.credited_eur_cents)

    if boosts:
        PaymentOrder.objects.filter(pk__in=[b.pk for b in boosts]).update(deal_id=deal.pk)
    # A zero fee still needs the source link to return the deposit at funding.
    if not credit:
        return 0
    ledger.record_deposit_credit(
        deposit_order_id=deposit.pk,
        balance_order_id=order.pk,
        owner_id=order.owner_id,
        amount_eur_cents=credit,
        boosts=boosts,
        deal_id=deal.pk,
    )
    _recompute_order_money(order)
    if order.status == PaymentOrder.Status.PAID:
        _fund_deal_if_covered(order, route=route)
    return credit


def _fund_deal_if_covered(order: PaymentOrder, *, route: FundingRoute | None = None) -> bool:
    """Hand a fully covered balance order to the Deal funding service."""

    if order.purpose != PaymentOrder.Purpose.DEAL_BALANCE or order.deal_id is None:
        return False
    if order.outstanding_eur_cents > 0 or order.cancelled_at is not None:
        return False

    from apps.deals.services import fund_deal

    result = fund_deal(deal_id=order.deal_id, order_id=order.pk)
    if result.changed:
        terms = result.terms
        ledger.record_deal_funding(
            deal_id=order.deal_id,
            order_id=order.pk,
            traveler_id=result.traveler_id,
            traveler_reward_eur_cents=int(terms["traveler_reward_minor"]),
            platform_fee_eur_cents=int(terms["platform_fee_minor"]),
        )
        # Separate recognition keeps Boost commission visible in finance.
        if int(terms.get("boost_amount_minor") or 0) > 0 and terms.get(
            "boost_economics_version"
        ) == "additive_commission_v2":
            ledger.record_deal_boost_allocation(
                deal_id=order.deal_id,
                order_id=order.pk,
                traveler_id=result.traveler_id,
                traveler_boost_eur_cents=int(terms["boost_traveler_bonus_minor"]),
                platform_boost_eur_cents=int(terms["boost_platform_fee_minor"]),
            )
        create_snapshot(
            deal_id=order.deal_id,
            traveler_id=result.traveler_id,
            amount_eur_cents=int(terms["traveler_total_minor"]),
            order=order,
            route=route,
        )
        _refund_unused_deposit(order)
    return result.changed


def _refund_unused_deposit(order: PaymentOrder) -> None:
    """Return the part of the credited posting payment this Deal did not need.

    The deal's terms carry the posting price exactly (FP), so nothing is left
    over today; this stays as the guard that money is never held against
    nothing. Anything left goes back on the posting payment's own capture at
    its frozen rate. The refund key makes a
    replayed funding event answer the refund that exists instead of raising a
    second one; Chargily has no refund API, so its refund waits in the manual
    queue as any Chargily refund does.
    """

    deposit_id = order.credit_source_id
    if deposit_id is None:
        return
    deposit = PaymentOrder.objects.select_for_update(no_key=True).filter(
        pk=deposit_id
    ).first()
    if deposit is None:
        return
    from .payout_domain import source_refunded_cents

    boost_credit = order.deal.terms.boost_amount_minor + order.deal.terms.boost_platform_fee_minor
    unused = uncredited_deposit_cents(deposit, order.credited_eur_cents - boost_credit)
    if unused <= 0:
        return
    for source in applied_sources(deposit):
        if unused <= 0:
            break
        already = source_refunded_cents(source)
        chunk = min(unused, int(source.amount_eur_cents) - already)
        if chunk <= 0:
            continue
        request_refund(
            order_id=deposit.pk,
            attempt_id=source.pk,
            amount_eur_cents=chunk,
            reason=PaymentRefund.Reason.DEPOSIT_UNUSED,
            requested_by_id=None,
        )
        unused -= chunk


# --- checkout ----------------------------------------------------------------


def settlement_amounts(
    *,
    payment_currency: str,
    amount_eur_cents: int,
    policy: Phase3Policy,
    fx_source: PaymentAttempt | None = None,
) -> dict:
    """What one rail would collect for a canonical EUR obligation.

    **The settlement currency is the rail's, not the payer's.** It arrives here
    from `gateway.payment_currency` and nowhere else; the checkout contract
    refuses a request that so much as names a currency. There is therefore no
    Stripe-in-dinars and no Chargily-in-euros to construct, from a client or
    from an admin screen.

    Shared by `_resolve_amounts` — which freezes the result onto an attempt —
    and by the availability preview the payment screen renders. One function so
    the figure a payer is shown and the figure a provider is charged cannot
    drift apart.
    """

    payment_currency = payment_currency.upper()
    if payment_currency == "EUR":
        return {
            "amount_eur_cents": amount_eur_cents,
            "payment_currency": "EUR",
            "provider_amount_minor": amount_eur_cents,
            "provider_amount_exponent": CURRENCY_EXPONENTS["EUR"],
            "fx_rate_micros": None,
            "fx_source": "",
            "fx_settings_version": None,
            "fx_snapshot_at": None,
        }

    if payment_currency != "DZD":
        raise ProviderError(
            f"No configured FX policy for {payment_currency}.",
            provider_code="unsupported_currency",
        )
    rate_micros = fx_source.fx_rate_micros if fx_source else policy.chargily.eur_dzd_rate_micros
    provider_amount = convert_eur_cents(
        amount_eur_cents, to_currency="DZD", rate_micros=rate_micros
    )
    if provider_amount < policy.chargily.min_amount_dzd:
        raise ProviderError(
            "The converted amount is below the provider's minimum charge.",
            provider_code="amount_below_provider_minimum",
        )
    return {
        "amount_eur_cents": amount_eur_cents,
        "payment_currency": "DZD",
        "provider_amount_minor": provider_amount,
        "provider_amount_exponent": CURRENCY_EXPONENTS["DZD"],
        "fx_rate_micros": rate_micros,
        "fx_source": fx_source.fx_source if fx_source else (
            f"business_settings_v{policy.settings_version.version}"
            ".payments.chargily.eur_dzd_rate_micros"
        ),
        "fx_settings_version": fx_source.fx_settings_version if fx_source else policy.settings_version,
        "fx_snapshot_at": fx_source.fx_snapshot_at if fx_source else None,
    }


def provider_options(
    policy: Phase3Policy,
    *,
    amount_eur_cents: int | None = None,
    guest_only: bool = False,
) -> list[dict]:
    """The payer-facing rail list, with what each rail would actually charge.

    One list, one authority. The client picks a rail from this and renders the
    figures in it; it does not know that Stripe means euros, does not convert
    anything, and has no currency of its own to offer. That is the whole repair
    for a screen that read as "choose a payment method, then choose a currency"
    — a combination like Stripe-in-dinars was never orderable, and now it is not
    presentable either.

    `amount_eur_cents` is optional because the standalone providers endpoint has
    no obligation in hand. With it, each row carries a settlement preview.

    The preview is **indicative**. A Chargily row shows today's admin rate; the
    rate that binds is snapshotted onto the PaymentAttempt when the checkout is
    created, and changing the admin setting afterwards does not move it.
    """

    rows: list[dict] = []
    for item in available_providers(policy, guest_only=guest_only):
        row = item.as_dict()
        if amount_eur_cents is not None and amount_eur_cents > 0:
            row.update(
                _settlement_preview(
                    item=item, amount_eur_cents=amount_eur_cents, policy=policy
                )
            )
        rows.append(row)
    return rows


@dataclass(frozen=True, slots=True)
class PaymentOptions:
    providers: list[dict]
    refusal: str | None = None
    can_resume: bool = False


def _matches_resume(attempt, *, mode, route):
    return source_matches(
        attempt, currency=route.method.currency, mode=mode,
        rate=route.fx_source.fx_rate_micros if route.fx_source else None,
    )


def _boost_source(order, request, *, incoming=None):
    from apps.boosts.services import BoostError, boost_payment_source
    from apps.core.phase4_policy import InvalidPhase4Policy

    try:
        return boost_payment_source(order, request, incoming=incoming)
    except BoostError as exc:
        raise FundingRefused(exc.code, str(exc)) from exc
    except (NoActiveBusinessSettings, InvalidPhase4Policy) as exc:
        raise FundingRefused("payment_unavailable", "Boosts are currently unavailable.") from exc


def order_payment_options(order, *, guest_only=False, policy=None, lock=False, resume=None):
    """Selectable rails for this order and a safe reason when none qualify."""
    from .mode_safety import require_order_mode

    if not order.is_collectable:
        return PaymentOptions([], "order_not_collectable")
    amount = order.outstanding_eur_cents
    if amount <= 0:
        return PaymentOptions([], "nothing_outstanding")
    try:
        policy = policy or phase3_policy()
        require_order_mode(order)
    except (NoActiveBusinessSettings, InvalidPaymentPolicy):
        return PaymentOptions([], "payment_unavailable")
    except ProviderConfigurationInvalid as exc:
        return PaymentOptions([], exc.code)

    boost_source = None
    if order.purpose == PaymentOrder.Purpose.BOOST:
        try:
            boost_source = _boost_source(order, order.delivery_request)
        except FundingRefused as exc:
            return PaymentOptions([], exc.code)
    deal_balance = order.purpose == PaymentOrder.Purpose.DEAL_BALANCE
    if deal_balance:
        if not settings.PAYOUT_PROFILES_ENABLED:
            return PaymentOptions([], "payout_profiles_disabled")
        sources = applied_sources(order)
        methods = order_methods(order, lock=lock)
        if not any(method.enabled for method in methods):
            return PaymentOptions([], "payout_preference_required")
    rows = []
    can_resume = False
    refusals = set()
    for item in available_providers(policy, guest_only=guest_only):
        if not item.available:
            continue
        fx_source = None
        resumable = resume is not None and item.provider == resume.provider and item.credential_mode == resume.provider_mode
        if boost_source:
            if (item.provider != boost_source.provider or item.credential_mode != boost_source.provider_mode):
                refusals.add("payment_currency_not_accepted")
                continue
            fx_source = boost_source
        if deal_balance:
            try:
                route = preflight(
                    order=order, provider=item.provider, mode=item.credential_mode,
                    methods=methods, sources=sources,
                )
            except (FundingRefused, ProviderConfigurationInvalid) as exc:
                refusals.add(exc.code)
                continue
            fx_source = route.fx_source
            resumable = resumable and _matches_resume(resume, mode=item.credential_mode, route=route)
        preview = _settlement_preview(
            item=item, amount_eur_cents=amount, policy=policy, fx_source=fx_source,
            resume=resume if resumable else None,
        )
        if preview.get("available") is False:
            refusals.add(preview["unavailable_reason"])
            continue
        rows.append({**item.as_dict(), **preview})
        if resumable:
            can_resume = True
    reason = next(
        (code for code in ("funding_route_unavailable",
                           "amount_below_provider_minimum", "provider_configuration_invalid",
                           "payment_currency_not_accepted") if code in refusals),
        "payment_unavailable",
    )
    return PaymentOptions(rows, None if rows else reason, can_resume)


def _settlement_preview(
    *, item, amount_eur_cents: int, policy: Phase3Policy,
    fx_source: PaymentAttempt | None = None, resume: PaymentAttempt | None = None,
) -> dict:
    """One rail's charge for one obligation, or why it cannot take it."""

    preview: dict = {
        "canonical_currency": "EUR",
        "canonical_amount_eur_cents": amount_eur_cents,
        "settlement_currency": item.payment_currency,
    }
    if not item.payment_currency:
        return preview
    try:
        amounts = (
            {
                "provider_amount_minor": resume.provider_amount_minor,
                "provider_amount_exponent": resume.provider_amount_exponent,
                "fx_rate_micros": resume.fx_rate_micros,
                "fx_settings_version": resume.fx_settings_version,
            }
            if resume else settlement_amounts(
                payment_currency=item.payment_currency,
                amount_eur_cents=amount_eur_cents,
                policy=policy,
                fx_source=fx_source,
            )
        )
    except ProviderError as exc:
        # A rail that cannot take *this* amount — a dinar total under
        # Chargily's floor — is unavailable for this obligation specifically.
        # Showing it as tappable and failing at the tap is the behaviour this
        # phase exists to remove.
        preview["available"] = False
        # Only when nothing else was already wrong: a rail that is switched off
        # *and* below its floor should still say it is switched off, which is
        # the fact an operator acts on.
        if item.available:
            preview["unavailable_reason"] = exc.provider_code or exc.code
        return preview
    preview.update(
        {
            "settlement_amount_minor": amounts["provider_amount_minor"],
            "settlement_amount_exponent": amounts["provider_amount_exponent"],
            "settlement_amount": format_minor(
                amounts["provider_amount_minor"],
                exponent=amounts["provider_amount_exponent"],
            ),
        }
    )
    if amounts["fx_rate_micros"]:
        preview.update(
            {
                "fx_rate_micros": amounts["fx_rate_micros"],
                "eur_dzd_rate": format_rate(amounts["fx_rate_micros"]),
                "rate_settings_version": amounts["fx_settings_version"].version,
                "rate_is_indicative": fx_source is None and resume is None,
            }
        )
    return preview


def _resolve_amounts(
    *,
    order: PaymentOrder,
    gateway,
    policy: Phase3Policy,
    fx_source: PaymentAttempt | None = None,
) -> dict:
    """Decide what this attempt collects, in canonical and provider units.

    The canonical figure is the order's outstanding EUR. Any conversion is done
    from the versioned admin rate and then frozen onto the attempt: the provider
    is told an amount, never a rate, and the rate that was used is reproducible
    from the attempt row alone forever after.

    The currency comes from `gateway.payment_currency` — the rail decides what
    it settles in. No caller passes one, and none may.
    """

    return settlement_amounts(
        payment_currency=gateway.payment_currency,
        amount_eur_cents=order.outstanding_eur_cents,
        policy=policy,
        fx_source=fx_source,
    )


def start_checkout(
    *,
    order_id: int,
    provider: str,
    actor_id: int | None,
    guest_link: GuestPaymentLink | None = None,
    policy: Phase3Policy | None = None,
    guest_email: str = "",
    restart: bool = False,
    local_currency: bool = False,
) -> CheckoutSession:
    """Open a hosted checkout for an order.

    The provider call happens outside the database transaction on purpose: an
    external HTTP round trip must never be holding a row lock on a financial
    obligation. The attempt row is written first so its id is the stable
    idempotency key we hand the provider, which is what makes a retried
    checkout reuse the provider's own session instead of creating a second one.

    A guest link is read again under the order lock (`_recheck_guest_link`),
    so the attempt is bound to a link that is live at that moment and belongs
    to this order.

    One order has at most one checkout that can collect (G1). Only the member
    who opened it is handed it again. Anyone else, and that member on another
    rail or amount, replaces it. No checkout is handed out or opened while
    another of the order's checkouts is live (`LIVE_CHECKOUT`): each is
    settled first (`settle_checkout`), with no lock held, and only its
    provider's confirmation lets the next look go on. Every case that cannot
    be settled now answers `CheckoutInProgress`, and a session is returned
    only with a URL to visit. A `restart` never hands the owner's own open
    checkout back: it is closed and replaced, the same path another rail takes.
    So is one opened for the other choice of `local_currency`: whether Stripe
    may offer the payer their own money is fixed when a checkout opens.
    """

    policy = policy or phase3_policy()
    gateway = resolve_gateway_for_checkout(
        policy, provider, guest=guest_link is not None
    )
    if not guest_receipt_email_required():
        # Never kept, nor sent to the provider, when no receipt is sent to it,
        # whichever surface supplied it.
        guest_email = ""
    guest_email = guest_email[:254]

    refused: tuple[int, datetime | None] | None = None
    for _ in range(CHECKOUT_ROUNDS):
        action, attempt = _checkout_step(
            order_id=order_id,
            provider=provider,
            actor_id=actor_id,
            guest_link=guest_link,
            policy=policy,
            gateway=gateway,
            guest_email=guest_email,
            refused=refused,
            restart=restart,
            local_currency=local_currency,
        )
        refused = None
        if action == "reuse":
            return CheckoutSession(attempt=attempt, created=False)
        if action == "open":
            break
        # The order lock is released: the provider calls below never hold it.
        if action == "settle":
            _settle_before_checkout(attempt)
            continue
        try:
            recover_checkout_attempt(attempt_id=attempt.pk)
        except RECOVERY_RETRYABLE_ERRORS as exc:
            # Unreachable, or this deployment's credentials refused: the
            # checkout may still exist, so the key is kept for the next tap.
            _release_opening_claim(attempt)
            raise CheckoutInProgress(
                "The open checkout could not be recovered yet."
            ) from exc
        except ProviderError:
            # Refused for good. The next look abandons the attempt, but only
            # if this claim still owns it and no checkout was stored meanwhile.
            refused = (attempt.pk, attempt.opening_until)
    else:
        raise CheckoutInProgress("The open checkout changed while it was replaced.")

    order = attempt.order
    try:
        result = gateway.create_checkout(_checkout_request(attempt))
    except ProviderError as exc:
        if (
            isinstance(exc, ProviderUnavailable)
            and attempt.provider in RECOVERABLE_CHECKOUT_PROVIDERS
        ):
            # The provider may have opened the checkout before its answer was
            # lost. The attempt keeps its key, so the next tap recovers that
            # checkout instead of opening a second one. Nobody holds its URL.
            _release_opening_claim(attempt)
            logger.warning(
                "finance.checkout_create_unconfirmed order=%s provider=%s",
                order_id,
                provider,
            )
            raise
        with transaction.atomic():
            failed = PaymentAttempt.objects.select_for_update(no_key=True).get(
                pk=attempt.pk
            )
            if (
                failed.status == PaymentAttempt.Status.CREATED
                and not failed.provider_session_id
            ):
                # Only while no checkout is stored on it: one stored by a
                # recovery may have been handed out, and only its provider
                # ends it.
                failed.status = PaymentAttempt.Status.FAILED
                failed.failure_code = exc.code
                failed.failure_message = str(exc)[:255]
                failed.save(
                    update_fields=[
                        "status",
                        "failure_code",
                        "failure_message",
                        "updated_at",
                    ]
                )
                _enqueue_payment_failed_email(attempt=failed, order=order)
        logger.warning(
            "finance.checkout_failed order=%s provider=%s code=%s",
            order_id,
            provider,
            exc.code,
        )
        raise

    route_refusal = None
    with transaction.atomic():
        locked = lock_payment_order_aggregate(order_id)
        order = locked.order
        stored = PaymentAttempt.objects.select_for_update(no_key=True).get(
            pk=attempt.pk
        )
        if (
            stored.status == PaymentAttempt.Status.CREATED
            and not stored.provider_session_id
        ):
            _store_checkout(stored, result)
        if (
            stored.status != PaymentAttempt.Status.CHECKOUT_PENDING
            or stored.close_requested_at is not None
            or stored.provider_session_id != result.provider_session_id
            or not stored.checkout_url
        ):
            # Replaced, or being closed, while the provider call was out. Its
            # hosted URL is not handed out, and the payer is told to try again
            # (G1).
            logger.info(
                "finance.checkout_superseded_in_flight order=%s attempt=%s",
                order_id,
                stored.pk,
            )
            raise CheckoutInProgress("This checkout was replaced while opening.")
        if order.purpose == PaymentOrder.Purpose.BOOST:
            try:
                _boost_source(order, locked.request_graph.request, incoming=stored)
            except FundingRefused as exc:
                _record_close_intent(stored, at=timezone.now())
                route_refusal = exc
        if order.purpose == PaymentOrder.Purpose.DEAL_BALANCE:
            sources = applied_sources(order)
            try:
                preflight(
                    order=order, provider=stored.provider, mode=stored.provider_mode,
                    methods=order_methods(order, lock=True), sources=sources, incoming=stored,
                )
            except (FundingRefused, ProviderConfigurationInvalid) as exc:
                _record_close_intent(stored, at=timezone.now())
                route_refusal = exc
    if route_refusal is not None:
        raise route_refusal
    return CheckoutSession(attempt=stored, created=True)


def _store_checkout(attempt: PaymentAttempt, result) -> None:
    """Store the checkout a provider opened on a locked, still waiting attempt.

    The attempt then ends no later than its provider stops the checkout
    collecting: a lapsed checkout is never handed back as payable, and the
    expiry and reconciliation jobs run by the earlier deadline (G1).
    """

    attempt.provider_session_id = result.provider_session_id
    attempt.checkout_url = result.checkout_url
    attempt.status = PaymentAttempt.Status.CHECKOUT_PENDING
    fields = ["provider_session_id", "checkout_url", "status", "updated_at"]
    if result.expires_at is not None and (
        attempt.expires_at is None or result.expires_at < attempt.expires_at
    ):
        attempt.expires_at = result.expires_at
        fields.append("expires_at")
    attempt.save(update_fields=fields)
    if "expires_at" in fields:
        _schedule_attempt_jobs(attempt)


def _schedule_attempt_jobs(attempt: PaymentAttempt) -> None:
    """Schedule, or move, an attempt's expiry and its checkout's settle job (G1)."""

    expires_at = attempt.expires_at or (timezone.now() + timedelta(hours=1))
    schedule_job(
        kind=ScheduledJob.Kind.ATTEMPT_EXPIRY,
        key=f"attempt_expiry:{attempt.pk}",
        run_at=expires_at,
        payload={"attempt_id": attempt.pk},
        max_attempts=CHECKOUT_JOB_ATTEMPTS,
    )
    schedule_job(
        kind=ScheduledJob.Kind.PROVIDER_RECONCILE,
        key=f"provider_reconcile:{attempt.pk}",
        run_at=expires_at + timedelta(minutes=5),
        payload={"attempt_id": attempt.pk},
        max_attempts=CHECKOUT_JOB_ATTEMPTS,
    )


def _release_opening_claim(attempt: PaymentAttempt) -> None:
    """Let the next request recover `attempt` at once, if this one still owns it.

    Called when the provider could not be reached: waiting out the claim would
    only keep the payer waiting (G1).
    """

    PaymentAttempt.objects.filter(
        pk=attempt.pk,
        provider_session_id="",
        opening_until=attempt.opening_until,
    ).update(opening_until=timezone.now())


def _checkout_step(
    *,
    order_id: int,
    provider: str,
    actor_id: int | None,
    guest_link: GuestPaymentLink | None,
    policy: Phase3Policy,
    gateway,
    guest_email: str,
    refused: tuple[int, datetime | None] | None,
    restart: bool,
    local_currency: bool,
) -> tuple[str, PaymentAttempt]:
    """One look at the order's checkouts under the order lock (G1).

    Answers what `start_checkout` does next: "reuse" the open attempt, "open"
    the new one written here, or "settle" or "recover" an attempt at its
    provider once the lock is released.

    While a payment of the order is held (`HELD_PAYMENT`) nothing is opened or
    handed out: `PaymentUnderReview`. Whether a checkout can still take a
    payment is the provider's fact, never the attempt's status: a stored
    checkout is live until its provider confirmed it final (`LIVE_CHECKOUT`),
    recorded with a terminal status. So a live checkout of another
    attempt, from whatever path or release left it, is settled before anything
    else, and the open attempt's own checkout is handed back only to the
    member who opened it, else settled. A checkout that is not live is
    replaced. An attempt with no checkout stored was never handed out, since a
    URL leaves the server only after it is stored: once the request that owns
    it is past its window, it is recovered first where its frozen request can
    be repeated, so the provider keeps one checkout, and abandoned once that
    was refused under the same claim (`refused`) or cannot be tried. A
    payment already settling is never replaced.
    """

    with transaction.atomic():
        locked = lock_payment_order_aggregate(order_id)
        order = locked.order
        if guest_link is not None:
            guest_link = _recheck_guest_link(order=order, link_id=guest_link.pk)
            from apps.accounts.deletion import lock_member

            owner = lock_member(order.owner_id)
            if owner is not None and owner.deletion_confirmed_at is not None:
                raise GuestLinkInvalid("This payment link is not valid.")
        elif actor_id is None or order.owner_id != actor_id:
            raise NotAuthorized("Only the owner may pay this obligation.")
        else:
            from apps.accounts.deletion import refuse_leaving

            refuse_leaving(order.owner_id)
        if (
            order.purpose == PaymentOrder.Purpose.POSTING_DEPOSIT
            and order.is_collectable
            and locked.request_graph.request.status
            != ParcelRequest.Status.AWAITING_DEPOSIT
        ):
            raise OrderNotCollectable(
                "This parcel no longer takes a payment.", order_status=order.status
            )
        if (
            order.purpose == PaymentOrder.Purpose.POSTING_DEPOSIT
            and order.is_collectable
            and locked.request_graph is not None
        ):
            from apps.parcels.approval import pin_approval  # noqa: WPS433 (late import)

            pin_approval(locked.request_graph.request, checkout=True)
        if order.purpose == PaymentOrder.Purpose.DEAL_BALANCE and order.is_collectable:
            from apps.deals.services import funding_refusal  # noqa: WPS433 (late import)

            refusal = funding_refusal(locked.deal_aggregate, at=timezone.now())
            if refusal is not None:
                raise FundingRefused(refusal, "This booking can no longer be paid.")
        from .mode_safety import require_order_mode

        attempts = list(
            _checkout_candidates(order)
            .select_for_update(no_key=True)
            .order_by("pk")
        )
        facts = CheckoutFacts(
            order, attempts, actor_id, guest_link, {provider}, timezone.now(),
            provider=provider, refused=refused, resume_allowed=not restart,
        )
        decision = checkout_gate(facts)
        if isinstance(decision.refusal, GuestLinkInvalid):
            raise decision.refusal
        require_order_mode(order)
        if decision.refusal is not None and decision.action != "wait":
            raise decision.refusal

        fx_source = None
        mode = gateway.credential_mode()
        resume_allowed = decision.action != "reuse" or decision.attempt.provider_mode == mode
        if order.purpose == PaymentOrder.Purpose.BOOST:
            fx_source = _boost_source(order, locked.request_graph.request)
            if provider != fx_source.provider or mode != fx_source.provider_mode:
                raise FundingRefused("payment_currency_not_accepted", "Use the posting payment method.")
        if order.purpose == PaymentOrder.Purpose.DEAL_BALANCE:
            sources = applied_sources(order)
            methods = order_methods(order, lock=True)
            route = preflight(order=order, provider=provider, mode=mode, methods=methods, sources=sources)
            fx_source = route.fx_source
            if decision.action == "reuse":
                resume_allowed = _matches_resume(decision.attempt, mode=mode, route=route)
        if decision.action == "reuse":
            opened_locally = decision.attempt.checkout_request.get("local_currency", False)
            resume_allowed = resume_allowed and opened_locally == local_currency

        # The preflight can take time. Check expiry at handoff and date any new claim here.
        now = timezone.now()
        decision = checkout_gate(replace(
            facts, at=now, resume_allowed=not restart and resume_allowed
        ))
        if decision.refusal is not None:
            raise decision.refusal
        if decision.action != "reuse":
            amounts = _resolve_amounts(order=order, gateway=gateway, policy=policy, fx_source=fx_source)
        attempt = decision.attempt
        if attempt is not None:
            if decision.action == "settle":
                _record_close_intent(attempt, at=now)
            if decision.action == "recover":
                attempt.opening_until = now + CHECKOUT_OPENING_WINDOW
                attempt.save(update_fields=["opening_until", "updated_at"])
            if decision.action != "open":
                return decision.action, attempt
            attempt.status = PaymentAttempt.Status.CANCELLED
            attempt.failure_code = "superseded"
            attempt.save(update_fields=["status", "failure_code", "updated_at"])

        attempt = PaymentAttempt.objects.create(
            order=order,
            provider=provider,
            provider_mode=mode if mode in ("test", "live")
            else "legacy_unknown",
            mode_evidence="checkout_credential_mode",
            payer_id=actor_id,
            guest_link=guest_link,
            guest_email=guest_email,
            amount_eur_cents=amounts["amount_eur_cents"],
            payment_currency=amounts["payment_currency"],
            provider_amount_minor=amounts["provider_amount_minor"],
            provider_amount_exponent=amounts["provider_amount_exponent"],
            fx_rate_micros=amounts["fx_rate_micros"],
            fx_source=amounts["fx_source"],
            fx_settings_version=amounts["fx_settings_version"],
            fx_snapshot_at=amounts["fx_snapshot_at"] or (now if amounts["fx_rate_micros"] else None),
            idempotency_key=f"shiptrip-order-{order.pk}-{secrets.token_hex(8)}",
            status=PaymentAttempt.Status.CREATED,
            expires_at=now + timedelta(seconds=policy.attempt_ttl_seconds),
            opening_until=now + CHECKOUT_OPENING_WINDOW,
        )
        attempt.checkout_request = _new_checkout_request(
            attempt, local_currency=local_currency
        )
        attempt.save(update_fields=["checkout_request"])
        _schedule_attempt_jobs(attempt)
    return "open", attempt


@dataclass(frozen=True, slots=True)
class CheckoutFacts:
    order: PaymentOrder
    attempts: list[PaymentAttempt]
    actor_id: int | None
    guest_link: GuestPaymentLink | None
    available: set[str]
    at: datetime
    provider: str | None = None
    refused: tuple[int, datetime | None] | None = None
    resume_allowed: bool = True


@dataclass(frozen=True, slots=True)
class CheckoutDecision:
    state: str
    action: str = "open"
    attempt: PaymentAttempt | None = None
    refusal: Exception | None = None

    @property
    def resume_provider(self) -> str | None:
        return self.attempt.provider if self.action == "reuse" else None


def checkout_attempt_facts(attempts):
    return attempts.annotate(checkout_live=LIVE_CHECKOUT, checkout_held=HELD_PAYMENT)


def _checkout_candidates(order: PaymentOrder):
    return checkout_attempt_facts(
        order.attempts.filter(OUTSTANDING | Q(status__in=PaymentAttempt.OPEN_STATUSES))
    )


def checkout_gate(facts: CheckoutFacts) -> CheckoutDecision:
    """Decide a tap and its screen state from the same snapshot, without I/O."""

    order = facts.order
    link = facts.guest_link
    guest = link is not None
    closed = "paid" if order.status == PaymentOrder.Status.PAID else "inactive"
    amount = order.outstanding_eur_cents
    if not order.is_collectable or amount <= 0:
        if guest:
            refusal = GuestLinkInvalid("This payment link is not valid.")
        elif not order.is_collectable:
            refusal = OrderNotCollectable(
                "This obligation is no longer collecting payment.",
                order_status=order.status,
            )
        else:
            refusal = NothingOutstanding("This order has nothing left to collect.")
        return CheckoutDecision(closed, refusal=refusal)
    if link is not None and (
        link.revoked_at is not None
        or link.consumed_at is not None
        or link.expires_at <= facts.at
    ):
        return CheckoutDecision(
            "inactive", refusal=GuestLinkInvalid("This payment link is not valid.")
        )
    if getattr(order.owner, "deletion_confirmed_at", None) is not None:
        if guest:
            refusal: Exception = GuestLinkInvalid("This payment link is not valid.")
        else:
            from apps.accounts.permissions import leaving_refusal

            refusal = leaving_refusal()
        return CheckoutDecision("inactive", refusal=refusal)
    if facts.provider is not None and facts.provider not in facts.available:
        return CheckoutDecision(
            "ready", refusal=ProviderDisabled("This payment method is not available.")
        )
    if any(attempt.checkout_held for attempt in facts.attempts):
        return CheckoutDecision(
            "in_progress" if guest else "under_review",
            refusal=PaymentUnderReview("A payment for this order is being checked."),
        )

    def waiting(attempt, *, owner_state="in_progress"):
        if guest:
            return "in_progress"
        return "guest_paying" if attempt.guest_link_id else owner_state

    open_attempt = next(
        (a for a in facts.attempts if a.status in PaymentAttempt.OPEN_STATUSES), None
    )
    if open_attempt is not None and open_attempt.status == PaymentAttempt.Status.PROCESSING:
        return CheckoutDecision(
            waiting(open_attempt, owner_state="settling"),
            "wait",
            refusal=CheckoutInProgress("A payment for this order is settling."),
        )
    other_live = min(
        (a for a in facts.attempts if a is not open_attempt and a.checkout_live),
        key=lambda a: a.pk,
        default=None,
    )
    if other_live is not None:
        # A previous checkout may still collect. Its provider has to settle it.
        return CheckoutDecision(waiting(other_live), "settle", other_live)
    if open_attempt is None:
        return CheckoutDecision("ready")

    if open_attempt.checkout_live:
        unexpired = open_attempt.expires_at is None or open_attempt.expires_at > facts.at
        if (
            not guest
            and facts.resume_allowed
            and facts.actor_id is not None
            and open_attempt.payer_id == facts.actor_id
            and open_attempt.guest_link_id is None
            and open_attempt.provider in facts.available
            and facts.provider in (None, open_attempt.provider)
            and open_attempt.amount_eur_cents == amount
            and unexpired
            and open_attempt.close_requested_at is None
            and open_attempt.checkout_url
        ):
            return CheckoutDecision("resumable", "reuse", open_attempt)

        # A guest who taps can replace a checkout once its provider closes it.
        state = "guest_paying" if not guest and open_attempt.guest_link_id and unexpired else "ready"
        return CheckoutDecision(state, "settle", open_attempt)

    if facts.refused != (open_attempt.pk, open_attempt.opening_until):
        if open_attempt.opening_until is not None and open_attempt.opening_until > facts.at:
            return CheckoutDecision(
                "in_progress", "wait",
                refusal=CheckoutInProgress("This checkout is still being opened."),
            )
        if (
            open_attempt.provider in RECOVERABLE_CHECKOUT_PROVIDERS
            and open_attempt.checkout_request
            and open_attempt.created_at > facts.at - CHECKOUT_RECOVERY_LIMIT
        ):
            return CheckoutDecision("ready", "recover", open_attempt)
    return CheckoutDecision("ready", attempt=open_attempt)


def next_checkout(
    order: PaymentOrder,
    *,
    available: set[str],
    guest_link: GuestPaymentLink | None = None,
    attempts: list[PaymentAttempt] | None = None,
) -> CheckoutDecision:
    if attempts is None:
        attempts = list(_checkout_candidates(order))
    return checkout_gate(CheckoutFacts(
        order, attempts, order.owner_id, guest_link, available, timezone.now(),
    ))


def checkout_projection(order, *, attempts=None):
    if attempts is None:
        attempts = list(_checkout_candidates(order))
    # First find a possible same-payer resume. Its original terms only appear
    # if the same funding check used by the tap still accepts that attempt.
    facts = CheckoutFacts(order, attempts, order.owner_id, None,
                          {attempt.provider for attempt in attempts}, timezone.now())
    first = checkout_gate(facts)
    resume = first.attempt if first.action == "reuse" else None
    options = order_payment_options(order, resume=resume)
    decision = checkout_gate(replace(
        facts, available={row["provider"] for row in options.providers},
        resume_allowed=options.can_resume,
    ))
    return options, decision


def _record_close_intent(attempt: PaymentAttempt, *, at: datetime) -> None:
    """Mark a locked attempt's checkout to be closed, before any provider is asked.

    From then on it is never handed out again, and any request or job may
    finish the close (G1). Its settle job is made due now in the caller's
    transaction, so the intent and its wake commit together (R2). Only a new
    intent wakes it: asked again, the job keeps its backoff, so a provider
    outage is not read hot.
    """

    if attempt.close_requested_at is None:
        attempt.close_requested_at = at
        attempt.save(update_fields=["close_requested_at", "updated_at"])
        _arm_checkout_settle(attempt.pk)


def _settle_before_checkout(attempt: PaymentAttempt) -> None:
    """Settle a live checkout a new checkout is waiting on, or answer in progress.

    Returns once its provider confirmed it can take no further payment, its
    outcome recorded if it took one. Anything else (an error, a payment being
    made or settling through it) answers `CheckoutInProgress`, and its settle
    job, armed with the close intent, follows it up (G1).
    """

    try:
        note = settle_checkout(attempt_id=attempt.pk)
    except ProviderError as exc:
        logger.warning(
            "finance.checkout_settle_unconfirmed order=%s attempt=%s code=%s",
            attempt.order_id,
            attempt.pk,
            exc.code,
        )
        raise CheckoutInProgress("The open checkout could not be closed.") from exc
    if note in LIVE_CHECKOUT_NOTES:
        logger.info(
            "finance.checkout_settle_waiting order=%s attempt=%s note=%s",
            attempt.order_id,
            attempt.pk,
            note,
        )
        raise CheckoutInProgress("The open checkout is taking a payment.")


def guest_return_proof(attempt: PaymentAttempt) -> str:
    """What only this guest's browser brings back from the provider.

    The order's owner knows the return page's address too, and must not read
    there which currency, so which country, the guest paid from.
    """

    return salted_hmac(
        "finance.guest_return", str(attempt.pk), algorithm="sha256"
    ).hexdigest()


def forget_checkout_email(attempts) -> None:
    """Erase the payer's email frozen in finished checkout requests.

    An open one keeps it: recovering the checkout replays the same request.
    """

    for attempt in (
        attempts.filter(status__in=PaymentAttempt.TERMINAL_STATUSES)
        .exclude(checkout_request__customer_email="")
        .filter(checkout_request__has_key="customer_email")
        .select_for_update(no_key=True, of=("self",))
        .order_by("pk")
    ):
        attempt.checkout_request["customer_email"] = ""
        attempt.save(update_fields=("checkout_request",))


def _card_page_signer() -> signing.Signer:
    return signing.Signer(salt="finance.card_page", sep=".")


def card_page_token(attempt: PaymentAttempt | int) -> str:
    """URL-safe signed token naming one payment attempt for Wassla's card page."""

    attempt_id = attempt.pk if isinstance(attempt, PaymentAttempt) else int(attempt)
    return _card_page_signer().sign(str(attempt_id))


def resolve_card_page_attempt(token: str) -> PaymentAttempt | None:
    """Return the attempt named by `token`, or None on bad signature or unknown id."""

    if not token or len(token) > 256:
        return None
    try:
        raw_id = _card_page_signer().unsign(token)
    except signing.BadSignature:
        return None
    if not raw_id.isdigit():
        return None
    attempt_id = int(raw_id)
    if attempt_id <= 0:
        return None
    return (
        PaymentAttempt.objects.select_related("order__owner", "guest_link")
        .filter(pk=attempt_id)
        .first()
    )


def _new_checkout_request(attempt: PaymentAttempt, *, local_currency: bool) -> dict:
    """The provider request for a new attempt, as it is frozen on the row (G1)."""

    order = attempt.order
    success_url, failure_url, webhook_url = _checkout_urls(order, attempt.provider)
    card_page_url = (
        f"{_public_base_url()}/pay/card/{card_page_token(attempt)}"
        if attempt.provider == PaymentProvider.STRIPE
        else ""
    )
    if attempt.guest_link_id:
        success_url += f"&payer={guest_return_proof(attempt)}"
        customer_email = attempt.guest_email
    else:
        # Only Stripe asks for it; no other rail is told.
        customer_email = (
            order.owner.email if attempt.provider == PaymentProvider.STRIPE else ""
        )
    return asdict(
        CheckoutRequest(
            reference=str(order.public_reference),
            amount_minor=int(attempt.provider_amount_minor),
            currency=attempt.payment_currency,
            amount_exponent=int(attempt.provider_amount_exponent),
            idempotency_key=attempt.idempotency_key,
            success_url=success_url,
            failure_url=failure_url,
            webhook_url=webhook_url,
            description=_checkout_description(order),
            metadata={
                "order_reference": str(order.public_reference),
                "attempt_id": str(attempt.pk),
                "purpose": order.purpose,
            },
            customer_email=customer_email,
            card_page_url=card_page_url,
            local_currency=local_currency,
        )
    )


def _checkout_request(attempt: PaymentAttempt) -> CheckoutRequest:
    """The provider request for an attempt, exactly as it was first built.

    Recovery repeats create under the attempt's key, and a provider replays
    its first answer only for the same parameters. So the first call and every
    recovery send the request frozen on the attempt, never one rebuilt from
    settings that may have changed since (G1). An attempt that kept none that
    fits cannot be repeated: refused like a create its provider refused, so
    the attempt is abandoned rather than answered with a server error.
    """

    try:
        return CheckoutRequest(**attempt.checkout_request)
    except TypeError as exc:
        raise ProviderCheckoutRejected(
            "This attempt kept no request that can be repeated.",
            provider_code="checkout_request_unusable",
        ) from exc


def recover_checkout_attempt(*, attempt_id: int) -> str:
    """Store the checkout a lost request opened, by repeating its create (G1).

    Repeating the attempt's frozen request under its key returns the checkout
    the provider already opened. The network call runs outside any
    transaction. The checkout is stored only on an attempt still waiting for
    one. An attempt that ended meanwhile never had its checkout handed out, so
    that checkout is closed, never stored or published.
    """

    from .mode_safety import require_object_mode

    attempt = PaymentAttempt.objects.get(pk=attempt_id)
    if attempt.provider_session_id:
        return "checkout_handle_present"
    require_object_mode(attempt.provider_mode)
    gateway = get_gateway(attempt.provider)
    result = gateway.create_checkout(_checkout_request(attempt))
    with transaction.atomic():
        row = PaymentAttempt.objects.select_for_update(no_key=True).get(pk=attempt_id)
        if row.provider_session_id:
            return "checkout_handle_present"
        if row.status == PaymentAttempt.Status.CREATED:
            _store_checkout(row, result)
            return "checkout_handle_recovered"
    try:
        gateway.close_checkout(provider_session_id=result.provider_session_id)
    except ProviderError as exc:
        # Nobody holds its URL either way; the provider expires it in time.
        logger.warning(
            "finance.abandoned_checkout_close_unconfirmed attempt=%s code=%s",
            attempt_id,
            exc.code,
        )
    return "checkout_abandoned"


def expire_checkout_attempt(*, attempt_id: int) -> str:
    """End an attempt whose time is up, once its checkout cannot collect (G1).

    Our expiry is not the provider's: a Stripe session stays payable for a day
    unless it is expired. An attempt with no checkout stored was never handed
    out and ends now, unless the request that owns it is still opening it. One
    whose checkout is out is marked to be closed and settled
    (`settle_checkout`): it ends once its provider confirms the checkout
    final, and a payment made or settling through it is left to that
    payment's own outcome, the order staying reserved until then. Raises
    `ProviderError` when the provider confirms nothing.
    """

    order_id = PaymentAttempt.objects.values_list("order_id", flat=True).get(
        pk=attempt_id
    )
    with transaction.atomic():
        lock_payment_order_aggregate(order_id)
        attempt = PaymentAttempt.objects.select_for_update(no_key=True).get(
            pk=attempt_id
        )
        if attempt.status not in PaymentAttempt.OPEN_STATUSES:
            return "attempt_already_terminal"
        if attempt.status == PaymentAttempt.Status.PROCESSING:
            return "attempt_settling"
        if not attempt.provider_session_id:
            if attempt.opening_until is not None and (
                attempt.opening_until > timezone.now()
            ):
                return "attempt_opening"
            return reconcile_attempt(attempt_id=attempt_id, outcome="expired")
        _record_close_intent(attempt, at=timezone.now())
    # No lock is held across the provider calls.
    note = settle_checkout(attempt_id=attempt_id)
    if note == "checkout_settling":
        return "attempt_settling"
    if note in LIVE_CHECKOUT_NOTES:
        return "attempt_collecting"
    if note != "checkout_final":
        # The outcome its provider reported, recorded.
        return note
    return reconcile_attempt(attempt_id=attempt_id, outcome="expired")


def settle_checkout(*, attempt_id: int) -> str:
    """Drive one outstanding checkout to a fate its provider confirms (G1).

    The one place that decides what becomes of a checkout that may have been
    handed out, or of a payment it reported that is held, whichever path
    asks: a checkout being replaced, the expiry and settle jobs, an order
    that stopped collecting. No lock is held across the provider calls.

    Only an attempt still `OUTSTANDING` is read. The read's answer is one of
    six: paid and verified, or paid and not verified, both recorded through
    `reconcile_attempt`; final with no payment; open; processing; or
    unreadable (`ProviderError` raised). For a held payment, final with no
    payment releases it (`_release_hold`), and open, processing and
    unreadable change nothing. For a live checkout, a final outcome is
    recorded, processing is recorded as settling, and an open checkout stays
    open while its attempt may still be paid. Otherwise it is closed, and how
    its provider says it ended is recorded: only that word makes it final,
    with a terminal status in the same write.

    Answers one of `LIVE_CHECKOUT_NOTES` while the checkout may still take a
    payment, "payment_held" while a payment it reported is held, else
    "checkout_final" or the note of the outcome it recorded.
    """

    from .mode_safety import event_mode_allowed, require_object_mode

    if not PaymentAttempt.objects.filter(OUTSTANDING, pk=attempt_id).exists():
        # It can take no payment, and any it reported is accounted for.
        return "checkout_final"
    held = _payment_held(attempt_id)
    attempt = PaymentAttempt.objects.get(pk=attempt_id)
    require_object_mode(attempt.provider_mode)
    gateway = get_gateway(attempt.provider)
    snapshot = gateway.fetch_attempt(
        provider_session_id=attempt.provider_session_id,
        provider_payment_id=attempt.provider_payment_id,
    )
    if attempt.provider in ("stripe", "chargily") and not event_mode_allowed(
        snapshot.raw
    ):
        raise ProviderConfigurationInvalid(
            "The provider answered for another or unknown payment mode."
        )
    if snapshot.outcome == "succeeded":
        note = reconcile_attempt(
            attempt_id=attempt_id,
            outcome="succeeded",
            provider_payment_id=snapshot.provider_payment_id,
            provider_amount_minor=snapshot.amount_minor,
            provider_currency=snapshot.currency,
            charged_minor=snapshot.charged_minor,
            charged_currency=snapshot.charged_currency,
        )
        return "payment_held" if _payment_held(attempt_id) else note
    if held:
        if snapshot.outcome in FINAL_CHECKOUT_OUTCOMES:
            return _release_hold(attempt_id, outcome=snapshot.outcome)
        return "payment_held"
    if snapshot.outcome == "processing":
        reconcile_attempt(attempt_id=attempt_id, outcome="processing")
        return "checkout_settling"
    ended, failure_code = snapshot.outcome, ""
    if ended not in FINAL_CHECKOUT_OUTCOMES:
        # Read again after the provider call: a close asked for meanwhile, by
        # a request or an order that stopped collecting, is never deferred past.
        attempt.refresh_from_db(fields=["status", "close_requested_at", "expires_at"])
        time_up = (
            attempt.expires_at is not None and attempt.expires_at <= timezone.now()
        )
        if (
            attempt.status
            in (PaymentAttempt.Status.CREATED, PaymentAttempt.Status.CHECKOUT_PENDING)
            and attempt.close_requested_at is None
            and not time_up
        ):
            return "checkout_open"
        ended = gateway.close_checkout(provider_session_id=attempt.provider_session_id)
        if ended == CHECKOUT_COLLECTED:
            # Its provider says a payment is being made through it. Recorded as
            # settling, the provider's word kept, so every path and screen
            # waits for that payment's own outcome; read again shortly.
            reconcile_attempt(attempt_id=attempt_id, outcome="processing")
            return "checkout_collecting"
        if ended == CHECKOUT_CLOSED:
            # Closed unpaid by this call: an attempt still waiting on it ends
            # as its time or its replacement says.
            ended = "expired" if time_up else "cancelled"
        if ended == "cancelled" and attempt.close_requested_at is not None:
            failure_code = "superseded"
    note = reconcile_attempt(
        attempt_id=attempt_id, outcome=ended, failure_code=failure_code
    )
    # One that had ended already keeps its status: now its checkout is final.
    return "checkout_final" if note == "already_terminal" else note


def _payment_held(attempt_id: int) -> bool:
    """Whether a payment reported through this attempt is held (G1)."""

    return PaymentAttempt.objects.filter(HELD_PAYMENT, pk=attempt_id).exists()


def _unverified_reason(
    attempt: PaymentAttempt, *, amount_minor, currency: str
) -> tuple[str, str] | None:
    """Why a reported payment is not verified, or None when it is (G1).

    The one meaning of "verified": the provider states an amount that is a
    whole number of minor units and equals what this attempt asked for, and a
    currency equal to the attempt's. Anything missing, fractional or
    different is not verified.
    """

    expected = int(attempt.provider_amount_minor)
    whole = type(amount_minor) is int or (
        type(amount_minor) is float and amount_minor.is_integer()
    )
    if not whole:
        return (
            "amount_unverifiable",
            f"The provider reported no whole amount ({amount_minor!r}).",
        )
    if int(amount_minor) != expected:
        return (
            "amount_mismatch",
            f"Provider reported {int(amount_minor)}, expected {expected}.",
        )
    if str(currency or "").upper() != attempt.payment_currency:
        return (
            "currency_mismatch",
            f"Provider reported {currency or 'no currency'}, "
            f"expected {attempt.payment_currency}.",
        )
    return None


def _hold_payment(
    attempt: PaymentAttempt,
    *,
    code: str,
    message: str,
    provider_payment_id: str,
    fields: list[str],
) -> str:
    """Hold a locked attempt's reported payment until it is accounted for (G1).

    Money may have moved, so nothing is applied and nothing is forgotten: the
    order takes no new payment (`HELD_PAYMENT`) until a verified report
    applies it, its provider's read releases it, or staff record what became
    of it. No email says the payment failed, and one queued earlier is
    withdrawn. The reported payment's id is kept for staff to name. A success
    after a disposition clears it (the audit log keeps it) and its payment's
    id replaces the one stored. The settle job, which reads the provider
    meanwhile, is armed in the transaction that records the hold, whichever
    path found it, and only on the way in: the same report twice changes
    nothing, and the job's own later reads keep their backoff.
    """

    if _payment_held(attempt.pk):
        return attempt.failure_code
    attempt.status = PaymentAttempt.Status.FAILED
    attempt.failure_code = code
    attempt.failure_message = message[:255]
    fields = [*fields, "status", "failure_code", "failure_message", "updated_at"]
    if code == PAID_AFTER_DISPOSITION:
        attempt.provider_payment_id = provider_payment_id[:255]
        attempt.operational_resolution = ""
        attempt.operational_resolved_at = None
        attempt.operational_resolved_by = None
        attempt.operational_resolution_reason = ""
        attempt.operational_return_reference = ""
        attempt.operational_returned_amount_minor = None
        fields += [
            "provider_payment_id",
            "operational_resolution",
            "operational_resolved_at",
            "operational_resolved_by",
            "operational_resolution_reason",
            "operational_return_reference",
            "operational_returned_amount_minor",
        ]
    elif provider_payment_id and not attempt.provider_payment_id:
        attempt.provider_payment_id = provider_payment_id[:255]
        fields.append("provider_payment_id")
    attempt.save(update_fields=fields)
    if "provider_payment_id" in fields:
        rearm_early_reversals(attempt)
    _cancel_payment_failed_emails(attempt=attempt)
    logger.error(
        "finance.payment_held attempt=%s provider=%s code=%s",
        attempt.pk,
        attempt.provider,
        code,
    )
    _arm_checkout_settle(attempt.pk)
    return code


@transaction.atomic
def _release_hold(attempt_id: int, *, outcome: str) -> str:
    """End a held payment whose provider's read says its checkout took none (G1).

    Under the attempt's row lock, which staff take to record a disposition:
    only a hold staff never closed, and never one only staff may end
    (`paid_after_disposition`). It becomes an ordinary failed attempt.
    """

    attempt = PaymentAttempt.objects.select_for_update(no_key=True).get(pk=attempt_id)
    if not _payment_held(attempt_id):
        return "checkout_final"
    if attempt.failure_code == PAID_AFTER_DISPOSITION:
        return "payment_held"
    attempt.failure_code = outcome
    attempt.failure_message = "Its provider reports no payment through this checkout."
    attempt.save(update_fields=["failure_code", "failure_message", "updated_at"])
    logger.warning(
        "finance.payment_hold_released attempt=%s outcome=%s", attempt.pk, outcome
    )
    _publish_payment_failed(attempt, attempt.order)
    return "payment_released"


def _arm_checkout_settle(attempt_id: int, *, run_at: datetime | None = None) -> None:
    """Make sure a checkout's settle job is pending, due no later than `run_at`.

    The settle job (`provider_reconcile`) is the one durable obligation that
    drives a checkout to a fate its provider confirms, and it completes only
    once that fate is known. So it is armed again here whatever an earlier
    run left it as: finished, failed after its retries, or cancelled. A run
    in progress is due again by `run_at` once it ends, whatever it answers
    (G1).
    """

    _arm_job(
        kind=ScheduledJob.Kind.PROVIDER_RECONCILE,
        key=f"provider_reconcile:{attempt_id}",
        payload={"attempt_id": attempt_id},
        max_attempts=CHECKOUT_JOB_ATTEMPTS,
        run_at=run_at or timezone.now(),
    )


def _arm_job(
    *, kind: str, key: str, payload: dict, max_attempts: int, run_at: datetime
) -> None:
    """Make the job under `key` pending, due no later than `run_at`."""

    with transaction.atomic():
        job, created = ScheduledJob.objects.get_or_create(
            key=key,
            defaults={
                "kind": kind,
                "run_at": run_at,
                "payload": payload,
                "max_attempts": max_attempts,
            },
        )
        if created:
            return
        # Read under the job's row lock, taken after any other: a run cannot
        # end, nor the job be claimed, between this read and the write below.
        job = ScheduledJob.objects.select_for_update(no_key=True).get(pk=job.pk)
        now = timezone.now()
        if job.status == ScheduledJob.Status.RUNNING:
            # Asked again while it runs, perhaps on facts the run read before:
            # whatever the run then answers, it is due again by then
            # (`jobs._complete_run`). Later than its claim, so the run's end
            # tells this request apart.
            due = max(run_at, now)
            if job.locked_at is not None and job.run_at > job.locked_at:
                due = min(due, job.run_at)
            ScheduledJob.objects.filter(pk=job.pk).update(run_at=due, updated_at=now)
            return
        if job.status == ScheduledJob.Status.PENDING:
            if job.run_at > run_at:
                ScheduledJob.objects.filter(pk=job.pk).update(
                    run_at=run_at, updated_at=now
                )
            return
        # Finished, failed after its retries, or cancelled: pending again,
        # with its full budget.
        ScheduledJob.objects.filter(pk=job.pk).update(
            status=ScheduledJob.Status.PENDING,
            run_at=run_at,
            attempts=0,
            max_attempts=max_attempts,
            locked_at=None,
            locked_by="",
            completed_at=None,
            resolution="",
            resolved_at=None,
            resolved_by=None,
            resolution_reason="",
            updated_at=now,
        )


def arm_outstanding_attempts(*, limit: int = 100) -> int:
    """Give each outstanding attempt without one a pending settle job (G1, R3).

    Run by the job loop on every cycle. An outstanding attempt (`OUTSTANDING`)
    always has a settle job that is pending or running, since that job
    reports done only once the attempt is no longer outstanding. One with
    none, or with one that finished, failed or was cancelled, is armed: due
    now, or after the capped retry delay when its tries ran out, so a provider
    that keeps failing is not read hot. A pending job is never pulled
    forward. Taken in id order up to `limit`; an armed one leaves the unarmed
    set, so every attempt is armed within a known number of cycles. Returns
    how many were armed.
    """

    from .jobs import _retry_delay

    settle_job = ScheduledJob.objects.filter(
        key=Concat(
            Value("provider_reconcile:"),
            Cast(OuterRef("pk"), output_field=CharField()),
        )
    )
    unarmed = list(
        PaymentAttempt.objects.filter(OUTSTANDING)
        .filter(
            ~Exists(
                settle_job.filter(
                    status__in=(
                        ScheduledJob.Status.PENDING,
                        ScheduledJob.Status.RUNNING,
                    )
                )
            )
        )
        .annotate(ran_out=Exists(settle_job.filter(status=ScheduledJob.Status.FAILED)))
        .order_by("pk")
        .values_list("pk", "ran_out")[:limit]
    )
    now = timezone.now()
    for attempt_id, ran_out in unarmed:
        _arm_checkout_settle(
            attempt_id,
            run_at=now + _retry_delay(CHECKOUT_JOB_ATTEMPTS) if ran_out else now,
        )
        logger.warning("finance.outstanding_attempt_rearmed attempt=%s", attempt_id)
    return len(unarmed)


def _checkout_description(order: PaymentOrder) -> str:
    """A description safe to show a guest and safe to send to a provider.

    Deliberately generic: it names the platform and the kind of payment and
    nothing about the parcel, the route, the recipient or the counterparty.
    """

    labels = {
        PaymentOrder.Purpose.POSTING_DEPOSIT: "Wassla delivery",
        PaymentOrder.Purpose.DEAL_BALANCE: "Wassla delivery",
        PaymentOrder.Purpose.BOOST: "Wassla delivery, extra reward",
    }
    return labels.get(order.purpose, "Wassla payment")


# --- provider event reconciliation -------------------------------------------


def apply_provider_event(event) -> EventOutcome:
    """Persist a verified event, then apply it through recoverable state.

    Receipt and successful application are deliberately different facts. The
    event and its recovery job commit first. If economic reconciliation fails,
    the event becomes retryable and the same provider event (or the durable
    job) may re-drive it. Provider uniqueness prevents duplicate effects; it no
    longer suppresses recovery.
    """

    record, duplicate, fingerprint_matches = _persist_provider_event(event)
    if not fingerprint_matches:
        return EventOutcome(
            handled=True,
            duplicate=True,
            note="event_id_payload_mismatch",
        )
    if record.processing_result in (
        PaymentProviderEvent.ProcessingResult.APPLIED,
        PaymentProviderEvent.ProcessingResult.IGNORED,
    ):
        return EventOutcome(handled=True, duplicate=True, note="duplicate_event")

    # Re-arm the durable job *before* trying inline. A redelivery of an event
    # whose recovery job had already exhausted its attempts would otherwise
    # depend entirely on this process surviving: if it is killed between here
    # and `_mark_event_retryable`, the job stays FAILED and nothing re-drives
    # the event. Re-arming first means the obligation is live in the database
    # even if this process never returns.
    _schedule_event_processing(record.pk, run_at=timezone.now())

    try:
        note = process_provider_event(event_id=record.pk)
    except Exception as exc:  # noqa: BLE001 - durable state owns the retry
        _mark_event_retryable(record.pk, exc)
        logger.exception(
            "finance.provider_event_retry_scheduled provider=%s event=%s",
            event.provider,
            event.event_id,
        )
        return EventOutcome(
            handled=True,
            duplicate=duplicate,
            note="retry_scheduled",
        )
    return EventOutcome(handled=True, duplicate=duplicate, note=note)


def _normalized_provider_event(event, attempt: PaymentAttempt | None) -> dict:
    """Safe fields sufficient to replay reconciliation after a process crash.

    The provider's payer address is kept only for an attempt opened with a
    guest receipt address, the one case where a receipt is owed: with
    receipts off it is never stored at all (G1).
    """

    keeps_address = (
        attempt is not None and attempt.guest_link_id is not None and attempt.guest_email
    )
    return {
        "outcome": event.outcome,
        "provider_session_id": event.provider_session_id,
        "provider_payment_id": event.provider_payment_id,
        "reference": event.reference,
        "amount_minor": event.amount_minor,
        "currency": event.currency,
        "guest_email": event.guest_email if keeps_address else "",
        "failure_code": event.failure_code,
        # Only when there is one, so an event stored before this existed still
        # matches its own replay.
        **(
            {
                "charged_minor": event.charged_minor,
                "charged_currency": event.charged_currency,
            }
            if event.charged_currency
            else {}
        ),
    }


def _provider_event_fingerprint(event, normalized: dict) -> str:
    canonical = json.dumps(
        {
            "provider": event.provider,
            "provider_event_id": event.event_id,
            "event_type": event.event_type,
            "normalized": normalized,
            "safe_payload": event.payload,
        },
        sort_keys=True,
        separators=(",", ":"),
        ensure_ascii=True,
    ).encode("utf-8")
    return hashlib.sha256(canonical).hexdigest()


def _persist_provider_event(event) -> tuple[PaymentProviderEvent, bool, bool]:
    attempt = _match_attempt(event)
    live_flag = (
        event.payload.get("livemode") if isinstance(event.payload, dict) else None
    )
    event_mode = (
        ("live" if live_flag else "test")
        if type(live_flag) is bool
        else "legacy_unknown"
    )
    normalized = _normalized_provider_event(event, attempt)
    fingerprint = _provider_event_fingerprint(event, normalized)
    # Which provider object this event was about, so a payout-domain event can
    # be correlated without re-reading the payload. Opaque ids only.
    payload_object = (event.payload or {}).get("data") or {}
    payload_object = payload_object.get("object") or {}
    payload_object = payload_object if isinstance(payload_object, dict) else {}
    duplicate = False
    try:
        with transaction.atomic():
            record = PaymentProviderEvent.objects.create(
                provider=event.provider,
                provider_event_id=event.event_id,
                provider_mode=event_mode,
                event_type=event.event_type,
                object_type=str(payload_object.get("object") or "")[:64],
                object_id=str(payload_object.get("id") or "")[:255],
                attempt=attempt,
                order=attempt.order if attempt else None,
                signature_verified=True,
                payload=event.payload,
                payload_fingerprint=fingerprint,
                normalized_event=normalized,
            )
            schedule_job(
                kind=ScheduledJob.Kind.PROVIDER_EVENT_PROCESS,
                key=f"provider_event_process:{record.pk}",
                run_at=timezone.now(),
                payload={"event_id": record.pk},
                max_attempts=32,
            )
    except IntegrityError:
        duplicate = True
        record = PaymentProviderEvent.objects.get(
            provider=event.provider,
            provider_event_id=event.event_id,
        )
        logger.info(
            "finance.duplicate_provider_event provider=%s event=%s state=%s",
            event.provider,
            event.event_id,
            record.processing_result,
        )

    # After contact expiry the stored attempt no longer carries a receipt
    # address. A replay must still match the original event byte for byte.
    if duplicate and "guest_email" not in record.normalized_event and event.guest_email:
        fingerprint = _provider_event_fingerprint(
            event, {**normalized, "guest_email": event.guest_email}
        )
    fingerprint_matches = not record.payload_fingerprint or (
        record.payload_fingerprint == fingerprint
    )
    if not fingerprint_matches:
        PaymentProviderEvent.objects.filter(pk=record.pk).exclude(
            processing_result__in=(
                PaymentProviderEvent.ProcessingResult.APPLIED,
                PaymentProviderEvent.ProcessingResult.IGNORED,
            )
        ).update(
            processing_result=PaymentProviderEvent.ProcessingResult.FAILED,
            last_error_code="event_id_payload_mismatch",
            last_error_message=(
                "The provider reused an event id with a different safe payload."
            ),
            processed_at=timezone.now(),
        )
    return record, duplicate, fingerprint_matches


def _provider_event_from_record(record: PaymentProviderEvent) -> ProviderEvent:
    data = dict(record.normalized_event or {})
    return ProviderEvent(
        provider=record.provider,
        event_id=record.provider_event_id,
        event_type=record.event_type,
        outcome=str(data.get("outcome") or "ignored"),
        provider_session_id=str(data.get("provider_session_id") or ""),
        provider_payment_id=str(data.get("provider_payment_id") or ""),
        reference=str(data.get("reference") or ""),
        amount_minor=data.get("amount_minor"),
        currency=str(data.get("currency") or ""),
        charged_minor=data.get("charged_minor"),
        charged_currency=str(data.get("charged_currency") or ""),
        guest_email=str(data.get("guest_email") or ""),
        failure_code=str(data.get("failure_code") or ""),
        payload=dict(record.payload or {}),
    )


def process_provider_event(*, event_id: int) -> str:
    """Apply one durable event at least once; every economic effect is idempotent."""

    with transaction.atomic():
        record = PaymentProviderEvent.objects.select_for_update(no_key=True).get(
            pk=event_id
        )
        if record.processing_result in (
            PaymentProviderEvent.ProcessingResult.APPLIED,
            PaymentProviderEvent.ProcessingResult.IGNORED,
        ):
            return f"event_{record.processing_result}"
        record.processing_result = PaymentProviderEvent.ProcessingResult.PROCESSING
        record.processing_attempts = int(record.processing_attempts) + 1
        record.processing_started_at = timezone.now()
        record.next_retry_at = None
        record.save(
            update_fields=[
                "processing_result",
                "processing_attempts",
                "processing_started_at",
                "next_retry_at",
            ]
        )

    from .payout_provider_events import (
        PLATFORM_PAYOUT_EVENTS,
        UNKNOWN_SOURCE_NOTES,
        handle_platform_event,
        rearm_unlinked_reversal_events,
    )
    from .mode_safety import event_mode_allowed

    if record.provider in ("stripe", "chargily") and not event_mode_allowed(record.payload):
        _finish_event(record.pk, PaymentProviderEvent.ProcessingResult.IGNORED, "mode_isolated")
        return "mode_isolated"

    if record.event_type in PLATFORM_PAYOUT_EVENTS:
        # Transfers, refunds, disputes and platform liquidity. These are payout
        # domain facts, not checkout attempts, so they never reach
        # `reconcile_attempt` and can never be matched against an order.
        note = handle_platform_event(record)
        # An event that was deliberately not acted on is `ignored`, not
        # `applied`. The distinction is what an operator reads when asking
        # whether a wrong-mode or unrecognised object had any effect.
        result = (
            PaymentProviderEvent.ProcessingResult.IGNORED
            if note
            in (
                "mode_isolated",
                "event_not_subscribed",
                "unknown_transfer",
                "transfer_retrieve_refused",
                "unknown_refund_source",
                "unknown_dispute_source",
                "external_refund_not_settled",
                "refund_retrieve_refused",
                "dispute_retrieve_refused",
                "transfer_id_missing",
                "refund_id_missing",
                "dispute_id_missing",
            )
            else PaymentProviderEvent.ProcessingResult.APPLIED
        )
        _finish_event(record.pk, result, note)
        if note in UNKNOWN_SOURCE_NOTES:
            # The payment may have committed while this event ran.
            rearm_unlinked_reversal_events(event_id=record.pk)
        return note

    durable_event = _provider_event_from_record(record)
    # Bound again on every run, by the stored ids alone: nothing written with
    # the record decides which attempt it touches (G1).
    attempt = _match_attempt(durable_event)
    if attempt is None:
        if durable_event.outcome == "succeeded":
            # Not ours by any id we stored, yet money moved: kept, retried and
            # finally left for a human, never applied to a guess.
            raise FinanceError(
                "A provider reported a payment for a checkout this server never stored."
            )
        note = "no_op_event" if durable_event.outcome == "ignored" else "unknown_checkout"
        _finish_event(record.pk, PaymentProviderEvent.ProcessingResult.IGNORED, note)
        return note

    if record.attempt_id != attempt.pk:
        PaymentProviderEvent.objects.filter(pk=record.pk).update(
            attempt=attempt,
            order_id=attempt.order_id,
        )
    if (
        record.provider_mode in ("test", "live")
        and attempt.provider_mode in ("test", "live")
        and record.provider_mode != attempt.provider_mode
    ):
        _finish_event(
            record.pk,
            PaymentProviderEvent.ProcessingResult.IGNORED,
            "provider_mode_mismatch",
        )
        return "provider_mode_mismatch"
    if durable_event.outcome == "ignored":
        _finish_event(
            record.pk,
            PaymentProviderEvent.ProcessingResult.IGNORED,
            "no_op_event",
        )
        return "no_op_event"

    note = reconcile_attempt(
        attempt_id=attempt.pk,
        outcome=durable_event.outcome,
        provider_payment_id=durable_event.provider_payment_id,
        provider_amount_minor=durable_event.amount_minor,
        provider_currency=durable_event.currency,
        charged_minor=durable_event.charged_minor,
        charged_currency=durable_event.charged_currency,
        guest_email=durable_event.guest_email,
        failure_code=durable_event.failure_code,
    )
    _finish_event(record.pk, PaymentProviderEvent.ProcessingResult.APPLIED, note)
    return note


def _match_attempt(event) -> PaymentAttempt | None:
    """The attempt that stored the provider object an event names, or none.

    An event is about the checkout it names, and binds only to the attempt
    that stored that checkout's id, or the payment id recorded with its
    success. A checkout's id is stored before its URL leaves the server, so
    nobody can pay through a checkout this server has not stored, and an
    event naming none it stored is about nothing of ours. Nothing else an
    event carries (an order reference, metadata a request set, an attempt id)
    ever binds it: anything able to open a checkout on the same account can
    write those, and an order has many attempts (G1).
    """

    queryset = PaymentAttempt.objects.select_related("order")
    if event.provider_session_id:
        found = queryset.filter(
            provider=event.provider, provider_session_id=event.provider_session_id
        ).first()
        if found is not None:
            return found
    if event.provider_payment_id:
        return queryset.filter(
            provider=event.provider, provider_payment_id=event.provider_payment_id
        ).first()
    return None


def _finish_event(event_id: int, result: str, note: str) -> None:
    PaymentProviderEvent.objects.filter(pk=event_id).update(
        processing_result=result,
        processing_note=note[:255],
        last_error_code="",
        last_error_message="",
        next_retry_at=None,
        processed_at=timezone.now(),
    )
    # A running job writes its own end (R4).
    ScheduledJob.objects.filter(
        key=f"provider_event_process:{event_id}",
        status=ScheduledJob.Status.PENDING,
    ).update(
        status=ScheduledJob.Status.SUCCEEDED,
        last_result=note[:255],
        last_error="",
        locked_at=None,
        locked_by="",
        completed_at=timezone.now(),
        updated_at=timezone.now(),
    )


def rearm_early_reversals(attempt: PaymentAttempt) -> None:
    """Call after storing a payment's id: a dispute may have arrived before it."""

    if attempt.provider != PaymentProvider.STRIPE:
        return
    from .payout_provider_events import rearm_unlinked_reversal_events

    payment_id = attempt.provider_payment_id
    transaction.on_commit(
        lambda: rearm_unlinked_reversal_events(payment_id=payment_id), robust=True
    )


def _schedule_event_processing(event_id: int, *, run_at: datetime) -> None:
    """Ensure a live durable obligation to finish applying one event."""

    schedule_job(
        kind=ScheduledJob.Kind.PROVIDER_EVENT_PROCESS,
        key=f"provider_event_process:{event_id}",
        run_at=run_at,
        payload={"event_id": event_id},
        max_attempts=EVENT_JOB_ATTEMPTS,
        reactivate_failed=True,
    )


def rearm_event_processing(event_id: int) -> None:
    """Process an event again, whatever its job became, even while it runs."""

    _arm_job(
        kind=ScheduledJob.Kind.PROVIDER_EVENT_PROCESS,
        key=f"provider_event_process:{event_id}",
        payload={"event_id": event_id},
        max_attempts=EVENT_JOB_ATTEMPTS,
        run_at=timezone.now(),
    )


def _mark_event_retryable(event_id: int, exc: Exception) -> None:
    record = PaymentProviderEvent.objects.filter(pk=event_id).first()
    if record is None or record.processing_result in (
        PaymentProviderEvent.ProcessingResult.APPLIED,
        PaymentProviderEvent.ProcessingResult.IGNORED,
    ):
        return
    attempts = max(1, int(record.processing_attempts))
    retry_at = timezone.now() + timedelta(
        seconds=min(60 * (2 ** max(0, attempts - 1)), 6 * 3_600)
    )
    PaymentProviderEvent.objects.filter(pk=event_id).exclude(
        processing_result__in=(
            PaymentProviderEvent.ProcessingResult.APPLIED,
            PaymentProviderEvent.ProcessingResult.IGNORED,
        )
    ).update(
        processing_result=PaymentProviderEvent.ProcessingResult.RETRYABLE,
        last_error_code=type(exc).__name__[:64],
        last_error_message=str(exc)[:500],
        next_retry_at=retry_at,
        processed_at=None,
    )
    _schedule_event_processing(event_id, run_at=retry_at)


def _publish_payment_failed(attempt: PaymentAttempt, order: PaymentOrder) -> None:
    """Announce an attempt that ended without money on `payment.failed`.

    Announcing it on `payment.captured` would let a client render success for
    a payment that never happened.
    """

    _publish(
        channels.PAYMENT_FAILED,
        {
            **payment_resources(order),
            "order_reference": str(order.public_reference),
            "attempt_id": attempt.pk,
            "status": attempt.status,
            "failure_code": attempt.failure_code,
            "purpose": order.purpose,
        },
        targets=[order.owner_id],
    )


@transaction.atomic
def reconcile_attempt(
    *,
    attempt_id: int,
    outcome: str,
    provider_payment_id: str = "",
    provider_amount_minor: int | None = None,
    provider_currency: str = "",
    charged_minor: int | None = None,
    charged_currency: str = "",
    guest_email: str = "",
    failure_code: str = "",
) -> str:
    """Record a provider's word on one attempt, and reconcile its order.

    The one writer of `checkout_final_at`: a final outcome for a stored
    checkout is written in the same UPDATE as the terminal status it is
    recorded with (G1).

    A reported success is applied only when it is verified
    (`_unverified_reason`); otherwise it is held (`_hold_payment`). Under the
    attempt's row lock, which staff take too, an automatic path obeys what
    staff recorded: a success on an attempt they closed is never applied. A
    report of the payment a `returned` disposition names changes nothing; any
    other holds it again as `paid_after_disposition`, which only staff end.
    """

    # Read only immutable foreign keys first, then acquire the complete domain
    # aggregate before finance rows. This is the global cross-domain order used
    # by grace expiry, Deal cancellation, request cancellation and payment.
    order_id = PaymentAttempt.objects.values_list("order_id", flat=True).get(
        pk=attempt_id
    )
    locked = lock_payment_order_aggregate(order_id)
    order = locked.order
    attempt = PaymentAttempt.objects.select_for_update(no_key=True).get(pk=attempt_id)

    from .mode_safety import require_object_mode, require_order_mode

    require_object_mode(attempt.provider_mode)
    require_order_mode(order)

    # Every caller reports an outcome of the provider's for this stored
    # checkout, or how its provider confirmed it ended: it takes no further
    # payment. Saved only with the terminal status below (G1).
    final: list[str] = []
    if (
        outcome in FINAL_CHECKOUT_OUTCOMES
        and attempt.provider_session_id
        and attempt.checkout_final_at is None
    ):
        attempt.checkout_final_at = timezone.now()
        final = ["checkout_final_at"]

    # The provider's address replaces only one the guest gave at checkout: an
    # attempt opened with receipts off has none, and is never given one, so no
    # receipt is sent for it (G1).
    guest_email = (
        guest_email[:254] if attempt.guest_link_id and attempt.guest_email else ""
    )
    if guest_email and attempt.guest_email != guest_email:
        attempt.guest_email = guest_email
        attempt.save(update_fields=["guest_email", "updated_at"])

    if outcome == "processing":
        # A delayed payment method has been authorised but has not settled. The
        # attempt stays open and no money moves; the provider will follow with a
        # success or a failure.
        if attempt.status in PaymentAttempt.TERMINAL_STATUSES:
            return "already_terminal"
        if attempt.status != PaymentAttempt.Status.PROCESSING:
            attempt.status = PaymentAttempt.Status.PROCESSING
            attempt.save(update_fields=["status", "updated_at"])
        return "attempt_processing"

    if attempt.status in PaymentAttempt.TERMINAL_STATUSES:
        if attempt.status == PaymentAttempt.Status.SUCCEEDED:
            # A late duplicate success may carry card currency details the
            # first confirmation lacked; fill them once without re-applying.
            if (
                outcome == "succeeded"
                and not attempt.charged_currency
                and charged_currency in LOCAL_CURRENCIES
                and isinstance(charged_minor, int)
                and not isinstance(charged_minor, bool)
                and charged_minor > 0
                and provider_payment_id
                and provider_payment_id[:255] == attempt.provider_payment_id
                and _unverified_reason(
                    attempt,
                    amount_minor=provider_amount_minor,
                    currency=provider_currency,
                )
                is None
            ):
                attempt.charged_minor = charged_minor
                attempt.charged_currency = charged_currency
                attempt.save(
                    update_fields=["charged_minor", "charged_currency", "updated_at"]
                )
            _recompute_order_money(order)
            return "already_succeeded"
        if outcome != "succeeded":
            if final:
                attempt.save(update_fields=[*final, "updated_at"])
            return "already_terminal"
        # A success arriving after we locally expired or cancelled the attempt
        # is still real money: held or applied below, possibly unapplied.

    if outcome != "succeeded":
        attempt.status = {
            "failed": PaymentAttempt.Status.FAILED,
            "expired": PaymentAttempt.Status.EXPIRED,
            "cancelled": PaymentAttempt.Status.CANCELLED,
        }.get(outcome, PaymentAttempt.Status.FAILED)
        attempt.failure_code = (failure_code or outcome)[:64]
        attempt.save(update_fields=["status", "failure_code", "updated_at", *final])
        _recompute_order_money(order)
        _enqueue_payment_failed_email(attempt=attempt, order=order)
        _publish_payment_failed(attempt, order)
        return f"attempt_{attempt.status}"

    if attempt.operational_resolution:
        # Staff recorded what became of this payment (R5).
        if (
            attempt.operational_resolution
            == PaymentAttempt.OperationalResolution.RETURNED
            and provider_payment_id
            and provider_payment_id[:255] == attempt.provider_payment_id
        ):
            return "payment_already_returned"
        return _hold_payment(
            attempt,
            code=PAID_AFTER_DISPOSITION,
            message="A payment was reported after staff closed this item.",
            provider_payment_id=provider_payment_id,
            fields=final,
        )
    if attempt.failure_code == PAID_AFTER_DISPOSITION:
        # Held again after a disposition: only staff end it.
        return "payment_held"
    # A success has to state what was charged, verifiably. Applying anything
    # less would mean trusting the outcome label alone, which is exactly the
    # tampering surface this check exists to close.
    unverified = _unverified_reason(
        attempt, amount_minor=provider_amount_minor, currency=provider_currency
    )
    if unverified is not None:
        code, message = unverified
        return _hold_payment(
            attempt,
            code=code,
            message=message,
            provider_payment_id=provider_payment_id,
            fields=final,
        )

    now = timezone.now()
    # Money that the obligation cannot absorb is recorded honestly and refunded,
    # never quietly dropped and never allowed to fund anything twice.
    deal_balance = order.purpose == PaymentOrder.Purpose.DEAL_BALANCE
    refusal = None
    if deal_balance:
        from apps.deals.services import funding_refusal  # noqa: WPS433 (late import)

        refusal = funding_refusal(locked.deal_aggregate, at=now)
    elif (
        order.purpose == PaymentOrder.Purpose.POSTING_DEPOSIT
        and locked.request_graph.request.status
        != ParcelRequest.Status.AWAITING_DEPOSIT
    ):
        refusal = "order_closed"
    elif order.purpose == PaymentOrder.Purpose.BOOST:
        try:
            _boost_source(order, locked.request_graph.request, incoming=attempt)
        except FundingRefused as exc:
            refusal = exc.code
    absorbable = (
        order.cancelled_at is None
        and order.outstanding_eur_cents >= attempt.amount_eur_cents
        and (not deal_balance or order.is_collectable)
        and refusal is None
    )
    route = None
    if absorbable and deal_balance:
        sources = applied_sources(order)
        try:
            route = preflight(
                order=order, provider=attempt.provider, mode=attempt.provider_mode,
                methods=order_methods(order, lock=True), sources=sources, incoming=attempt,
            )
        except (FundingRefused, ProviderConfigurationInvalid):
            absorbable = False

    attempt.status = PaymentAttempt.Status.SUCCEEDED
    attempt.succeeded_at = now
    attempt.is_unapplied = not absorbable
    if provider_payment_id:
        attempt.provider_payment_id = provider_payment_id[:255]
    if charged_currency in LOCAL_CURRENCIES:
        # The exact figure the payer's bank shows. Euros alone are booked.
        attempt.charged_minor = charged_minor
        attempt.charged_currency = charged_currency
    attempt.save(
        update_fields=[
            "status",
            "succeeded_at",
            "is_unapplied",
            "provider_payment_id",
            "charged_minor",
            "charged_currency",
            "updated_at",
            *final,
        ]
    )
    if provider_payment_id:
        rearm_early_reversals(attempt)
    _cancel_payment_failed_emails(attempt=attempt)

    ledger.record_customer_payment(
        attempt_id=attempt.pk,
        order_id=order.pk,
        owner_id=order.owner_id,
        amount_eur_cents=int(attempt.amount_eur_cents),
        purpose=order.purpose,
        deal_id=order.deal_id,
    )

    if attempt.guest_link_id is not None:
        GuestPaymentLink.objects.filter(
            pk=attempt.guest_link_id, consumed_at__isnull=True
        ).update(consumed_at=now)

    if not absorbable:
        logger.warning(
            "finance.unapplied_payment attempt=%s order=%s status=%s reason=%s",
            attempt.pk,
            order.pk,
            order.status,
            refusal or "order_closed",
        )
        request_refund(
            order_id=order.pk,
            attempt_id=attempt.pk,
            amount_eur_cents=int(attempt.amount_eur_cents),
            reason=PaymentRefund.Reason.UNAPPLIED_PAYMENT,
            requested_by_id=None,
        )
        return "unapplied_payment_refunded"

    _recompute_order_money(order, at=now)

    if order.purpose == PaymentOrder.Purpose.POSTING_DEPOSIT:
        if order.status == PaymentOrder.Status.PAID:
            _publish_request_after_deposit(locked.request_graph.request, order)
    elif order.purpose == PaymentOrder.Purpose.BOOST:
        from apps.boosts.services import activate_boost

        activate_boost(order, locked.request_graph.request)
    elif order.purpose == PaymentOrder.Purpose.DEAL_BALANCE:
        _fund_deal_if_covered(order, route=route)

    captured = {
        **payment_resources(order),
        "order_reference": str(order.public_reference),
        "attempt_id": attempt.pk,
        "purpose": order.purpose,
        "amount_eur_cents": int(attempt.amount_eur_cents),
        "currency": "EUR",
    }
    if order.purpose == PaymentOrder.Purpose.POSTING_DEPOSIT:
        captured["request_status"] = locked.request_graph.request.status
    _publish(channels.PAYMENT_CAPTURED, captured, targets=[order.owner_id])
    _enqueue_guest_payment_receipt(attempt=attempt, order=order)
    return "applied"


# --- refunds -----------------------------------------------------------------


def refund_capacity_refusal(
    attempt: PaymentAttempt, amount_eur_cents: int
) -> RefundExceedsCapture | None:
    """Why ``attempt`` cannot fund a new refund of ``amount_eur_cents``, or ``None``.

    `request_refund` asks this under the order and attempt locks and raises
    the answer; the AI helper asks it without a lock, to refuse a refund it is
    preparing that could not succeed (plan L16), and asks again, through
    `request_refund`, when the admin confirms.
    """

    from .payout_domain import source_refunded_cents

    already = source_refunded_cents(attempt)
    captured = int(attempt.amount_eur_cents)
    if already + amount_eur_cents > captured:
        return RefundExceedsCapture(
            "A refund cannot exceed the captured amount.",
            captured=captured,
            already_refunded=already,
        )
    # The same euro can fund a Traveler payout or a Sender refund, never
    # both. A live payout reservation on this capture is money that is
    # already committed — or already gone — so it is subtracted here, under
    # the same lock the dispatch path takes, rather than discovered later
    # when the ledger no longer balances.
    from .payout_domain import source_reserved_cents

    reserved = source_reserved_cents(attempt)
    if already + reserved + amount_eur_cents > captured:
        return RefundExceedsCapture(
            "This capture is reserved for a Traveler payout and cannot also "
            "fund a refund of this size.",
            captured=captured,
            already_refunded=already,
            reserved_for_payout=reserved,
        )
    return None


def uncredited_deposit_cents(deposit: PaymentOrder, credited: int) -> int:
    """Money neither credited nor already promised back, including pending refunds."""
    promised = deposit.refunds.filter(attempt__is_unapplied=False).exclude(
        status=PaymentRefund.Status.FAILED
    ).aggregate(total=Sum("amount_eur_cents"))["total"]
    return deposit.paid_eur_cents - credited - (promised or 0)


def refuse_own_payment(actor_id, attempt: PaymentAttempt) -> None:
    from apps.admin_panel.permissions import refuse_own_subject

    order = attempt.order
    refuse_own_subject(
        actor_id, attempt.payer_id, order.owner_id,
        order.deal.traveler_id if order.deal_id else None,
    )


def awaiting_approval_refusal(attempt) -> RefundNotPermitted | None:
    """A posting payment stays whole while staff still have to approve its parcel:
    refusing the parcel is what returns it."""
    order = attempt.order
    if (
        order.purpose == PaymentOrder.Purpose.POSTING_DEPOSIT
        and not attempt.is_unapplied
        and order.delivery_request_id is not None
        and ParcelRequest.objects.filter(
            pk=order.delivery_request_id,
            status=ParcelRequest.Status.PENDING_APPROVAL,
        ).exists()
    ):
        return RefundNotPermitted(
            "A posting payment awaiting approval cannot be refunded by staff."
        )
    return None


def deal_backing_refusal(attempt, amount_eur_cents):
    """A staff refund cannot spend money already applied to a delivery."""
    if attempt.is_unapplied:
        return None
    order = attempt.order
    if order.purpose == PaymentOrder.Purpose.BOOST:
        return RefundAppliedToDeal("A paid Boost can only be refunded with its delivery.")
    if order.purpose == PaymentOrder.Purpose.DEAL_BALANCE:
        if not order.deal_id or not order.deal.funded_at:
            return None
    elif order.purpose == PaymentOrder.Purpose.POSTING_DEPOSIT:
        # Releasing a reservation clears the credit_source link.
        credited = PaymentOrder.objects.filter(credit_source=order).values_list(
            "credited_eur_cents", flat=True
        ).first()
        if not credited or amount_eur_cents <= uncredited_deposit_cents(order, credited):
            return None
    else:
        return None
    return RefundAppliedToDeal(
        "This payment is part of a paid delivery. Refund it through cancellation or dispute."
    )


def _next_refund_amount(attempt, amount_eur_cents):
    """Round the cumulative amount once, then subtract what was already promised."""
    if attempt.payment_currency == "EUR":
        return amount_eur_cents
    totals = attempt.refunds.exclude(status=PaymentRefund.Status.FAILED).aggregate(
        cents=Sum("amount_eur_cents"), minor=Sum("provider_amount_minor")
    )
    before = totals["cents"] or 0
    after = before + amount_eur_cents
    target = attempt.provider_amount_minor
    if after < attempt.amount_eur_cents:
        target = min(target, convert_eur_cents(
            after, to_currency=attempt.payment_currency, rate_micros=attempt.fx_rate_micros
        ))
    amount = target - (totals["minor"] or 0)
    if amount < 1:
        raise RefundExceedsCapture(
            "No refundable amount remains in the payment currency.",
            captured=attempt.amount_eur_cents, already_refunded=before,
        )
    return amount


def refund_key(attempt_id: int, reason: str) -> str:
    """Keep automatic refunds separate from past and future staff requests."""
    return f"refund:system:{attempt_id}:{reason}"


def _audit_staff_refund(refund: PaymentRefund, *, retry: bool = False) -> None:
    from apps.admin_panel.services import record_admin_action

    record_admin_action(
        actor=refund.requested_by,
        action="refund.requested",
        target=refund,
        before={"status": PaymentRefund.Status.FAILED} if retry else {},
        after={"status": refund.status, "amount_eur_cents": refund.amount_eur_cents},
        reason=refund.reason,
    )


def request_refund(
    *,
    order_id: int,
    attempt_id: int,
    amount_eur_cents: int,
    reason: str,
    requested_by_id: int | None,
    standalone: bool = False,
    idempotency_key: str | UUID | None = None,
) -> PaymentRefund:
    """Refund captured money against one attempt. Idempotent on the key.

    The guard is deliberately layered. This function refuses to exceed the
    attempt's own captured amount, `_recompute_order_money` clamps the order's
    refunded total, and the `fin_order_refund_within_capture` check constraint
    makes the invariant true at the database even if both were bypassed.
    """

    amount_eur_cents = require_positive_cents(amount_eur_cents)
    if standalone:
        if requested_by_id is None or reason not in PaymentRefund.STAFF_REASONS:
            raise RefundNotPermitted("Choose a staff refund reason.")
        if isinstance(idempotency_key, str):
            try:
                idempotency_key = UUID(idempotency_key)
            except ValueError:
                idempotency_key = None
        if not isinstance(idempotency_key, UUID):
            raise RefundNotPermitted("A valid refund request ID is required.")
        key = f"refund:staff:{requested_by_id}:{attempt_id}:{idempotency_key}"
    else:
        key = idempotency_key or refund_key(attempt_id, reason)

    from .mode_safety import require_object_mode

    with transaction.atomic():
        order = (lock_payment_order_aggregate(order_id).order if standalone
                 else _order_for_update(order_id))
        attempt = PaymentAttempt.objects.select_for_update(no_key=True).get(pk=attempt_id)
        require_object_mode(attempt.provider_mode)
        if attempt.order_id != order.pk:
            raise RefundNotPermitted("The attempt does not belong to this order.")
        if attempt.status != PaymentAttempt.Status.SUCCEEDED:
            raise RefundNotPermitted("Only a succeeded attempt can be refunded.")
        attempt.order = order
        if standalone:
            refuse_own_payment(requested_by_id, attempt)
        if standalone and (refusal := awaiting_approval_refusal(attempt)) is not None:
            raise refusal
        existing = PaymentRefund.objects.select_for_update(no_key=True).filter(
            idempotency_key=key
        ).first()
        if existing:
            require_object_mode(existing.provider_mode)
            if (
                existing.attempt_id != attempt.pk
                or existing.amount_eur_cents != amount_eur_cents
                or existing.reason != reason
                or existing.requested_by_id != requested_by_id
            ):
                raise RefundNotPermitted("This refund key belongs to a different request.")
            if existing.status != PaymentRefund.Status.FAILED:
                if existing.status != PaymentRefund.Status.SUCCEEDED:
                    _schedule_refund_reconciliation(existing.pk, run_at=timezone.now())
                return existing

        refusal = refund_capacity_refusal(attempt, amount_eur_cents)
        if standalone and refusal is None:
            refusal = deal_backing_refusal(attempt, amount_eur_cents)
        if refusal is not None:
            raise refusal

        provider_amount = _next_refund_amount(attempt, amount_eur_cents)
        if existing:
            if provider_amount != existing.provider_amount_minor:
                raise RefundNotPermitted("The original payment-currency amount is no longer available.")
            existing.status = PaymentRefund.Status.PENDING
            existing.requires_manual_action = True
            existing.next_retry_at = timezone.now()
            existing.save(update_fields=["status", "requires_manual_action", "next_retry_at", "updated_at"])
            _recompute_order_money(order)
            _schedule_refund_reconciliation(existing.pk, run_at=existing.next_retry_at)
            if standalone:
                _audit_staff_refund(existing, retry=True)
            return existing

        refund = PaymentRefund.objects.create(
            order=order,
            attempt=attempt,
            amount_eur_cents=amount_eur_cents,
            provider_amount_minor=provider_amount,
            provider=attempt.provider,
            provider_mode=attempt.provider_mode,
            idempotency_key=key,
            reason=reason,
            requested_by_id=requested_by_id,
            status=PaymentRefund.Status.PENDING,
        )
        schedule_job(
            kind=ScheduledJob.Kind.REFUND_RECONCILE,
            key=f"refund_reconcile:{refund.pk}",
            run_at=timezone.now(),
            payload={"refund_id": refund.pk},
            max_attempts=32,
        )
        _recompute_order_money(order)

        if standalone:
            _audit_staff_refund(refund)
        _enqueue_refund_status_email(refund=refund, status="pending")

    # The callback runs only after the outermost transaction commits. If this
    # request originated inside payment reconciliation or request cancellation,
    # no provider I/O can occur while those domain/finance locks are held. The
    # ScheduledJob row above is the crash-safe fallback if the process exits
    # before this callback runs.
    transaction.on_commit(
        lambda refund_id=refund.pk: _drive_refund_after_commit(refund_id),
        robust=True,
    )
    return refund


def _drive_refund_after_commit(refund_id: int) -> None:
    try:
        _settle_refund_with_provider(refund_id=refund_id)
    except Exception:  # noqa: BLE001 - the durable job owns recovery
        logger.exception("finance.refund_post_commit_drive_failed refund=%s", refund_id)


def _schedule_refund_reconciliation(refund_id: int, *, run_at: datetime) -> None:
    schedule_job(
        kind=ScheduledJob.Kind.REFUND_RECONCILE,
        key=f"refund_reconcile:{refund_id}",
        run_at=run_at,
        payload={"refund_id": refund_id},
        max_attempts=32,
        reactivate_failed=True,
    )


def _settle_refund_with_provider(*, refund_id: int) -> str:
    """Ask the provider about the refund, then reconcile the ledger.

    One provider call per drive, and never a second refund: a stored refund is
    read; an earlier drive whose answer was lost is searched for by its
    idempotency metadata before anything is created; only a refund that does
    not exist at the provider is posted. Refunds keep working after a provider
    has been disabled for new checkouts: the gateway is resolved through
    `get_gateway`, which ignores business availability entirely. A rail with no
    refund API (Chargily) leaves the row pending for the manual queue rather
    than being marked succeeded on faith.
    """

    with transaction.atomic():
        row = PaymentRefund.objects.select_for_update(no_key=True).get(pk=refund_id)
        from .mode_safety import require_object_mode

        require_object_mode(row.provider_mode)
        if row.status == PaymentRefund.Status.SUCCEEDED:
            return "already_succeeded"
        if row.status == PaymentRefund.Status.FAILED:
            return "failed"
        if row.provider_status in ("failed", "canceled", "by_hand"):
            # The provider has already given its final answer, or staff took it
            # over. Only a human can discharge this refund now.
            if not row.requires_manual_action:
                row.requires_manual_action = True
                row.save(update_fields=["requires_manual_action", "updated_at"])
            return "manual_action_required"
        earlier_drive = int(row.processing_attempts) > 0
        row.status = PaymentRefund.Status.PROCESSING
        row.processing_attempts = int(row.processing_attempts) + 1
        row.processing_started_at = timezone.now()
        row.last_provider_check_at = timezone.now()
        row.next_retry_at = None
        update_fields = [
            "status",
            "processing_attempts",
            "processing_started_at",
            "last_provider_check_at",
            "next_retry_at",
            "updated_at",
        ]
        if row.provider_status == "rejected":
            # Drop the old refusal before asking again, so a lost reply cannot
            # leave a stale refusal behind for manual settlement.
            row.provider_status = ""
            update_fields.append("provider_status")
        row.save(update_fields=update_fields)

    refund = PaymentRefund.objects.select_related("attempt", "order").get(pk=refund_id)
    attempt = refund.attempt
    provider_amount = refund.provider_amount_minor
    gateway = get_gateway(refund.provider)
    retrieve = getattr(gateway, "retrieve_refund", None)
    find = getattr(gateway, "find_refund", None)
    created = False

    try:
        if refund.provider_refund_id and retrieve is not None:
            result = retrieve(refund.provider_refund_id)
        elif earlier_drive and find is not None:
            result = find(
                provider_payment_id=attempt.provider_payment_id,
                idempotency_key=refund.idempotency_key,
            )
            if result is None:
                created = True
                result = gateway.refund(
                    RefundRequest(
                        provider_payment_id=attempt.provider_payment_id,
                        provider_session_id=attempt.provider_session_id,
                        amount_minor=provider_amount,
                        currency=attempt.payment_currency,
                        idempotency_key=refund.idempotency_key,
                        reason=refund.reason,
                    )
                )
        else:
            created = True
            result = gateway.refund(
                RefundRequest(
                    provider_payment_id=attempt.provider_payment_id,
                    provider_session_id=attempt.provider_session_id,
                    amount_minor=provider_amount,
                    currency=attempt.payment_currency,
                    idempotency_key=refund.idempotency_key,
                    reason=refund.reason,
                )
            )
    except ProviderUnavailable as exc:
        logger.warning(
            "finance.refund_provider_unavailable refund=%s code=%s", refund.pk, exc.code
        )
        _mark_refund_retryable(refund.pk, exc)
        return "provider_unavailable"
    except ProviderError as exc:
        with transaction.atomic():
            order = _order_for_update(refund.order_id)
            row = PaymentRefund.objects.select_for_update(no_key=True).get(pk=refund.pk)
            if row.status == PaymentRefund.Status.SUCCEEDED:
                return "already_succeeded"
            row.failure_code = exc.code[:64]
            row.failure_message = str(exc)[:255]
            # A provider refusal does not erase the customer's entitlement.
            # Keep a visible manual obligation instead of treating the money
            # as resolved merely because the automatic rail rejected it.
            row.status = PaymentRefund.Status.PENDING
            row.requires_manual_action = True
            row.next_retry_at = timezone.now() + timedelta(hours=6)
            fields = [
                "status",
                "failure_code",
                "failure_message",
                "requires_manual_action",
                "next_retry_at",
                "updated_at",
            ]
            if created:
                # Only a definite refusal by the provider may end as `rejected`.
                if isinstance(exc, RefundNotSupported):
                    row.provider_status = "unsupported"
                    fields.append("provider_status")
                elif isinstance(exc, ProviderCheckoutRejected):
                    row.provider_status = "rejected"
                    fields.append("provider_status")
            row.save(update_fields=fields)
            _recompute_order_money(order)
            if isinstance(exc, RefundNotSupported):
                logger.warning(
                    "finance.refund_requires_manual_settlement refund=%s provider=%s",
                    row.pk,
                    row.provider,
                )
            _schedule_refund_reconciliation(
                row.pk, run_at=row.next_retry_at or timezone.now()
            )
        return "manual_action_required"

    return apply_refund_observation(refund_id=refund_id, result=result)


def _charged_refund_mismatched(
    attempt: PaymentAttempt,
    refund: PaymentRefund,
    result: RefundResult,
    *,
    status: str,
) -> bool:
    """Validate a local-currency refund figure against the original card charge."""

    if not attempt.charged_currency:
        return False
    if not result.charged_currency and result.charged_minor is None:
        return False
    if result.charged_currency.upper() != attempt.charged_currency.upper():
        return True
    if (
        not isinstance(result.charged_minor, int)
        or isinstance(result.charged_minor, bool)
        or result.charged_minor <= 0
        or not attempt.charged_minor
    ):
        return True
    charged_total = int(attempt.charged_minor)
    reported = int(result.charged_minor)
    if int(refund.amount_eur_cents) == int(attempt.amount_eur_cents):
        return reported != charged_total
    share = (
        Decimal(charged_total)
        * Decimal(int(refund.amount_eur_cents))
        / Decimal(int(attempt.amount_eur_cents))
    )
    tolerance = max(Decimal(5), share * Decimal("0.01"))
    if abs(Decimal(reported) - share) > tolerance:
        return True
    if status not in ("failed", "canceled"):
        other_succeeded = int(
            PaymentRefund.objects.filter(
                attempt_id=attempt.pk,
                status=PaymentRefund.Status.SUCCEEDED,
                charged_currency=attempt.charged_currency,
                charged_minor__isnull=False,
            )
            .exclude(pk=refund.pk)
            .aggregate(total=Sum("charged_minor"))["total"]
            or 0
        )
        if other_succeeded + reported > charged_total:
            return True
    return False


def apply_refund_observation(*, refund_id: int, result: RefundResult) -> str:
    """Apply one provider answer about a refund. The one writer of that fact.

    Both the refund worker and the webhook path land here, so a replayed event
    and a polled answer converge. An answer that contradicts the local capture
    changes no status: it raises the manual flag, because two different
    amounts of money cannot both be right.
    """

    order_id = PaymentRefund.objects.values_list("order_id", flat=True).get(
        pk=refund_id
    )
    with transaction.atomic():
        order = _order_for_update(order_id)
        refund = (
            PaymentRefund.objects.select_for_update(no_key=True)
            .select_related("attempt")
            .get(pk=refund_id)
        )
        attempt = refund.attempt
        status = result.status or ("succeeded" if result.succeeded else "pending")

        if refund.settled_by_id is not None:
            if status in ("failed", "canceled"):
                return "settled_by_hand"
            if status == "succeeded":
                notice = {
                    "failure_code": "provider_refund_after_manual",
                    "provider_status": "succeeded",
                    "updated_at": timezone.now(),
                }
                if result.provider_refund_id and not refund.provider_refund_id:
                    notice["provider_refund_id"] = result.provider_refund_id[:255]
                PaymentRefund.objects.filter(pk=refund.pk).update(**notice)
                logger.error(
                    "finance.provider_refund_after_manual refund=%s provider=%s "
                    "provider_refund_id=%s",
                    refund.pk,
                    refund.provider,
                    result.provider_refund_id,
                )
                return "provider_refund_after_manual"
            return "stale_observation"

        mismatched = (
            (
                refund.provider_refund_id
                and result.provider_refund_id
                and refund.provider_refund_id != result.provider_refund_id
            )
            or (
                result.amount_minor is not None
                and int(result.amount_minor) != refund.provider_amount_minor
            )
            or (
                bool(result.currency)
                and result.currency.upper() != attempt.payment_currency
            )
            or (
                bool(result.payment_intent)
                and result.payment_intent != attempt.provider_payment_id
            )
            or _charged_refund_mismatched(attempt, refund, result, status=status)
        )
        if mismatched:
            # Leave the drive's PROCESSING claim, so the row reads as owed and
            # waiting for a person, never as being worked on.
            PaymentRefund.objects.filter(pk=refund.pk).update(
                requires_manual_action=True,
                failure_code="provider_refund_mismatch",
                updated_at=timezone.now(),
            )
            PaymentRefund.objects.filter(
                pk=refund.pk, status=PaymentRefund.Status.PROCESSING
            ).update(status=PaymentRefund.Status.PENDING, next_retry_at=None)
            logger.error(
                "finance.refund_provider_mismatch refund=%s provider=%s",
                refund.pk,
                refund.provider,
            )
            return "provider_refund_mismatch"

        if (
            refund.status == PaymentRefund.Status.SUCCEEDED
            and status not in ("succeeded", "failed", "canceled")
        ):
            return "stale_observation"

        fields = {
            "provider_status": status[:24],
            "updated_at": timezone.now(),
        }
        if result.provider_refund_id and not refund.provider_refund_id:
            fields["provider_refund_id"] = result.provider_refund_id[:255]
        if result.charged_currency in LOCAL_CURRENCIES:
            fields["charged_minor"] = result.charged_minor
            fields["charged_currency"] = result.charged_currency

        if status == "succeeded":
            PaymentRefund.objects.filter(pk=refund.pk).update(**fields)
            if refund.status == PaymentRefund.Status.SUCCEEDED:
                return "already_succeeded"
            mark_refund_succeeded(
                refund_id=refund.pk, provider_refund_id=result.provider_refund_id
            )
            return "succeeded"

        if status in ("failed", "canceled"):
            was_succeeded = refund.status == PaymentRefund.Status.SUCCEEDED
            fields.update(
                status=PaymentRefund.Status.PENDING,
                requires_manual_action=True,
                failure_code=(
                    "provider_refund_failed"
                    if status == "failed"
                    else "provider_refund_canceled"
                ),
                next_retry_at=None,
                processing_started_at=None,
            )
            if was_succeeded:
                # The sender was booked as repaid and is not. Reverse the
                # posting before presenting the refund as owing again.
                fields["succeeded_at"] = None
            PaymentRefund.objects.filter(pk=refund.pk).update(**fields)
            if was_succeeded:
                ledger.record_refund_reversal(
                    refund_id=refund.pk,
                    order_id=order.pk,
                    owner_id=order.owner_id,
                    amount_eur_cents=int(refund.amount_eur_cents),
                    purpose=order.purpose,
                    deal_id=order.deal_id,
                )
            ScheduledJob.objects.filter(
                kind=ScheduledJob.Kind.REFUND_RECONCILE,
                payload__refund_id=refund.pk,
                status=ScheduledJob.Status.PENDING,
            ).update(
                status=ScheduledJob.Status.SUCCEEDED,
                last_result="manual_action_required",
                last_error="",
                locked_at=None,
                locked_by="",
                completed_at=timezone.now(),
                updated_at=timezone.now(),
            )
            _recompute_order_money(order)
            logger.error(
                "finance.refund_failed_at_provider refund=%s provider=%s status=%s",
                refund.pk,
                refund.provider,
                status,
            )
            return "manual_action_required"

        # pending, requires_action, or a status this code does not know yet.
        retry_at = timezone.now() + timedelta(minutes=5)
        attempts = max(1, int(refund.processing_attempts))
        fields.update(status=PaymentRefund.Status.PENDING, next_retry_at=retry_at)
        # Only ever escalate here. Writing the flag unconditionally would clear
        # a manual obligation an earlier provider refusal had already raised.
        if attempts >= REFUND_MANUAL_ESCALATION_ATTEMPTS:
            fields["requires_manual_action"] = True
            logger.error(
                "finance.refund_escalated_to_operator refund=%s provider=%s "
                "attempts=%s code=provider_pending",
                refund.pk,
                refund.provider,
                attempts,
            )
        PaymentRefund.objects.filter(pk=refund.pk).update(**fields)
        _schedule_refund_reconciliation(refund.pk, run_at=retry_at)
        _recompute_order_money(order)
        return "provider_pending"


def _mark_refund_retryable(refund_id: int, exc: Exception) -> None:
    refund = PaymentRefund.objects.filter(pk=refund_id).first()
    if refund is None or refund.status == PaymentRefund.Status.SUCCEEDED:
        return
    attempts = max(1, int(refund.processing_attempts))
    retry_at = timezone.now() + timedelta(
        seconds=min(60 * (2 ** max(0, attempts - 1)), 6 * 3_600)
    )
    with transaction.atomic():
        order = _order_for_update(refund.order_id)
        row = PaymentRefund.objects.select_for_update(no_key=True).get(pk=refund_id)
        if row.status == PaymentRefund.Status.SUCCEEDED:
            return
        row.status = PaymentRefund.Status.PENDING
        row.failure_code = type(exc).__name__[:64]
        row.failure_message = str(exc)[:255]
        row.next_retry_at = retry_at
        # A rail that has been unreachable this many times is not going to fix
        # itself. Keep retrying, but stop relying on the retry: the customer is
        # owed this money and an operator has to be able to see that.
        if (
            attempts >= REFUND_MANUAL_ESCALATION_ATTEMPTS
            and not row.requires_manual_action
        ):
            row.requires_manual_action = True
            logger.error(
                "finance.refund_escalated_to_operator refund=%s provider=%s "
                "attempts=%s code=%s",
                row.pk,
                row.provider,
                attempts,
                row.failure_code,
            )
        row.save(
            update_fields=[
                "status",
                "failure_code",
                "failure_message",
                "next_retry_at",
                "requires_manual_action",
                "updated_at",
            ]
        )
        _recompute_order_money(order)
    _schedule_refund_reconciliation(refund_id, run_at=retry_at)


@transaction.atomic
def mark_refund_succeeded(
    *,
    refund_id: int,
    provider_refund_id: str = "",
    settled_by_id: int | None = None,
    settlement_reference: str = "",
    settlement_note: str = "",
) -> PaymentRefund:
    """Record that a refund actually completed. Idempotent.

    Two callers reach this. The provider adapter calls it when the rail
    confirms the refund, and an operator calls it through
    `settle_refund_manually` for a rail that has no refund API — Chargily has
    none, so its refunds are bank transfers a human makes and records. Both
    paths land here so the ledger entry and the order recomputation are
    identical either way.
    """

    # Global lock order: PaymentOrder before PaymentRefund.
    order_id = PaymentRefund.objects.values_list("order_id", flat=True).get(
        pk=refund_id
    )
    order = _order_for_update(order_id)
    refund = PaymentRefund.objects.select_for_update(no_key=True).get(pk=refund_id)
    if refund.status == PaymentRefund.Status.SUCCEEDED:
        return refund
    refund.status = PaymentRefund.Status.SUCCEEDED
    refund.provider_refund_id = (provider_refund_id or refund.provider_refund_id)[:255]
    refund.succeeded_at = timezone.now()
    refund.processing_started_at = None
    refund.next_retry_at = None
    refund.requires_manual_action = False
    refund.failure_code = ""
    refund.failure_message = ""
    if settled_by_id is not None:
        refund.settled_by_id = settled_by_id
        refund.settlement_reference = settlement_reference.strip()[:128]
        refund.settlement_note = settlement_note[:255]
    refund.save(
        update_fields=[
            "status",
            "provider_refund_id",
            "succeeded_at",
            "processing_started_at",
            "next_retry_at",
            "requires_manual_action",
            "failure_code",
            "failure_message",
            "settled_by",
            "settlement_reference",
            "settlement_note",
            "updated_at",
        ]
    )
    ledger.record_refund(
        refund_id=refund.pk,
        order_id=order.pk,
        owner_id=order.owner_id,
        amount_eur_cents=int(refund.amount_eur_cents),
        purpose=order.purpose,
        deal_id=order.deal_id,
        # A refund that failed after succeeding was reversed; settling it
        # again is a new fact and must not hit the first posting's key.
        sequence=LedgerTransaction.objects.filter(
            key__startswith=f"refund_reversal:{refund.pk}:"
        ).count(),
    )
    _recompute_order_money(order)
    # A running job writes its own end (R4).
    ScheduledJob.objects.filter(
        kind=ScheduledJob.Kind.REFUND_RECONCILE,
        payload__refund_id=refund.pk,
        status=ScheduledJob.Status.PENDING,
    ).update(
        status=ScheduledJob.Status.SUCCEEDED,
        last_result="refund_succeeded",
        last_error="",
        locked_at=None,
        locked_by="",
        completed_at=timezone.now(),
        updated_at=timezone.now(),
    )
    _publish(
        channels.PAYMENT_REFUNDED,
        {
            **payment_resources(order),
            "order_reference": str(order.public_reference),
            "refund_id": refund.pk,
            "amount_eur_cents": int(refund.amount_eur_cents),
            "currency": "EUR",
            "purpose": order.purpose,
        },
        targets=[order.owner_id],
    )
    _enqueue_refund_status_email(refund=refund, status="succeeded")
    return refund


def taken_back_by_bank(refund: PaymentRefund) -> bool:
    """Whether a card dispute on the refund's payment is open or was lost."""

    # Read in Python so a list can prefetch the disputes of all its rows.
    return any(
        dispute.status not in ("won", "warning_closed")
        for dispute in refund.attempt.providerdispute_set.all()
    )


def _refund_audit_state(refund: PaymentRefund) -> dict:
    return {"status": refund.status, "provider_status": refund.provider_status}


def _audit_refund(refund, action, actor_id, *, before, reason, **after) -> None:
    from apps.admin_panel.services import record_admin_action

    record_admin_action(
        actor=get_user_model().objects.get(pk=actor_id),
        action=action,
        target=refund,
        before=before,
        after={**_refund_audit_state(refund), **after},
        reason=reason,
        reference=refund.settlement_reference,
    )


MANUAL_SETTLEMENT_PROVIDER_STATUSES = frozenset(
    {"failed", "canceled", "unsupported", "by_hand"}
)


def manual_refund_settlement_refusal(
    refund: PaymentRefund,
) -> tuple[str, str] | None:
    """Why `refund` cannot be settled by hand right now, or None if it may be.

    Shared by `settle_refund_manually`, `take_refund_by_hand` and the staff
    refund page so none of them disagree about when money may be sent.
    """

    if refund.status == PaymentRefund.Status.SUCCEEDED:
        return ("already_settled", "This refund is already settled.")
    if refund.status not in (
        PaymentRefund.Status.PENDING,
        PaymentRefund.Status.PROCESSING,
    ):
        return (
            "not_open",
            "Only an unresolved refund can be settled by hand "
            f"(status={refund.status}).",
        )
    if taken_back_by_bank(refund):
        return (
            "taken_back_by_bank",
            "The payer's bank opened a dispute on this payment and has taken "
            "the money back or may still do it. Refunding it by hand would "
            "pay them twice.",
        )
    if (
        refund.status == PaymentRefund.Status.PROCESSING
        and refund.processing_started_at is not None
        and timezone.now() - refund.processing_started_at < timedelta(minutes=10)
    ):
        return (
            "provider_check_in_progress",
            "A provider answer for this refund is being checked right now; "
            "try again in a few minutes.",
        )
    if refund.provider != "chargily":
        if refund.provider_status == "rejected":
            return (
                "take_over_required",
                "The card refund was refused. Take it over before settling by hand.",
            )
        if refund.provider_status not in MANUAL_SETTLEMENT_PROVIDER_STATUSES:
            return (
                "awaiting_provider",
                "The payment provider has not given a final answer for this refund yet.",
            )
    return None


@transaction.atomic
def take_refund_by_hand(
    *, refund_id: int, admin_actor_id: int, reason: str
) -> PaymentRefund:
    """Stop automatic retries on a refused card refund so staff can pay it by hand.

    Idempotent: calling it twice when already taken over is a no-op.
    """

    reason = reason.strip()
    if not reason:
        raise RefundNotPermitted("Enter why you will send this refund by hand.")

    order_id = (
        PaymentRefund.objects.filter(pk=refund_id)
        .values_list("order_id", flat=True)
        .first()
    )
    if order_id is None:
        raise RefundNotPermitted("No such refund.")
    _order_for_update(order_id)
    refund = PaymentRefund.objects.select_for_update(no_key=True).get(pk=refund_id)
    from .mode_safety import require_object_mode

    require_object_mode(refund.provider_mode)
    refuse_own_payment(admin_actor_id, refund.attempt)
    if (
        refund.status == PaymentRefund.Status.PENDING
        and refund.provider_status == "by_hand"
    ):
        return refund
    if refund.status == PaymentRefund.Status.PROCESSING:
        raise RefundNotPermitted(
            "A provider answer for this refund is being checked right now; "
            "try again in a few minutes."
        )
    refusal = manual_refund_settlement_refusal(refund)
    if refusal is None or refusal[0] != "take_over_required":
        raise RefundNotPermitted(
            refusal[1]
            if refusal is not None
            else "This refund can already be settled by hand."
        )
    now = timezone.now()
    before = _refund_audit_state(refund)
    refund.provider_status = "by_hand"
    refund.requires_manual_action = True
    refund.next_retry_at = None
    refund.save(
        update_fields=[
            "provider_status",
            "requires_manual_action",
            "next_retry_at",
            "updated_at",
        ]
    )
    ScheduledJob.objects.filter(
        kind=ScheduledJob.Kind.REFUND_RECONCILE,
        payload__refund_id=refund.pk,
        status=ScheduledJob.Status.PENDING,
    ).update(
        status=ScheduledJob.Status.SUCCEEDED,
        last_result="manual_action_required",
        last_error="",
        locked_at=None,
        locked_by="",
        completed_at=now,
        updated_at=now,
    )
    _audit_refund(
        refund, "refund.taken_by_hand", admin_actor_id, before=before, reason=reason
    )
    return refund


@transaction.atomic
def settle_refund_manually(
    *,
    refund_id: int,
    admin_actor_id: int,
    settled_amount_minor: int,
    settlement_reference: str,
    settlement_note: str = "",
) -> PaymentRefund:
    """Close a refund an operator settled outside the provider.

    Chargily Pay v2 exposes no refund endpoint, so a Chargily refund is a bank
    transfer a human makes. Without this path the refund would sit `pending`
    forever and the order would stay `refund_pending` with no way to finish it —
    a real obligation the system could see but not discharge.

    A Stripe refund is settled by hand only once its provider answer is final
    (`failed`, `canceled`, `unsupported`) or after staff have taken a refused
    refund over (`by_hand`): paying the sender while Stripe may still return
    the money would pay them twice.

    The reference is mandatory and enforced by a database constraint: money
    leaving the platform with no actor and no reference is untraceable.
    """

    if not settlement_reference.strip():
        raise RefundNotPermitted("A manual refund settlement requires a reference.")
    order_id = (
        PaymentRefund.objects.filter(pk=refund_id)
        .values_list("order_id", flat=True)
        .first()
    )
    if order_id is None:
        raise RefundNotPermitted("No such refund.")
    # Global lock order: PaymentOrder before PaymentRefund.
    _order_for_update(order_id)
    refund = PaymentRefund.objects.select_for_update(no_key=True).get(pk=refund_id)
    from .mode_safety import require_object_mode

    require_object_mode(refund.provider_mode)
    refuse_own_payment(admin_actor_id, refund.attempt)
    if type(settled_amount_minor) is not int or settled_amount_minor != refund.provider_amount_minor:
        raise SettlementAmountMismatch("Enter the exact amount sent in the payment currency.")
    if refund.status == PaymentRefund.Status.SUCCEEDED:
        return refund
    refusal = manual_refund_settlement_refusal(refund)
    if refusal is not None:
        raise RefundNotPermitted(refusal[1])
    before = _refund_audit_state(refund)
    refund = mark_refund_succeeded(
        refund_id=refund_id,
        settled_by_id=admin_actor_id,
        settlement_reference=settlement_reference,
        settlement_note=settlement_note,
    )
    _audit_refund(
        refund, "refund.manually_settled", admin_actor_id, before=before,
        reason=settlement_note, settled_amount_minor=refund.provider_amount_minor,
    )
    return refund


def refund_order_in_full(
    *,
    order_id: int,
    reason: str,
    requested_by_id: int | None = None,
) -> list[PaymentRefund]:
    """Refund every applied capture on an order. Idempotent per attempt."""

    attempts = list(
        PaymentAttempt.objects.filter(
            order_id=order_id,
            status=PaymentAttempt.Status.SUCCEEDED,
            is_unapplied=False,
        ).order_by("pk")
    )
    refunds = []
    for attempt in attempts:
        outstanding = int(attempt.amount_eur_cents) - int(
            PaymentRefund.objects.filter(
                attempt=attempt,
                status__in=(
                    PaymentRefund.Status.PENDING,
                    PaymentRefund.Status.PROCESSING,
                    PaymentRefund.Status.SUCCEEDED,
                ),
            ).aggregate(total=Sum("amount_eur_cents"))["total"]
            or 0
        )
        if outstanding <= 0:
            continue
        refunds.append(
            request_refund(
                order_id=order_id,
                attempt_id=attempt.pk,
                amount_eur_cents=outstanding,
                reason=reason,
                requested_by_id=requested_by_id,
            )
        )
    return refunds


# --- order cancellation ------------------------------------------------------


@transaction.atomic
def cancel_order(*, order_id: int, reason: str) -> PaymentOrder:
    """Close an obligation so no further money is collected against it.

    Cancelling does not invent a refund decision. If captured money already
    won a race with this transition, cancellation is a no-op until every
    applied cent has a durable refund obligation. Domain cancellation flows
    that are allowed after payment create that obligation first. Otherwise it
    closes the collection window, which makes a later provider success land as
    an unapplied payment rather than funding a Deal that no longer exists.
    """

    order = lock_payment_order_aggregate(order_id).order
    if order.cancelled_at is not None:
        return order
    refund_obligated = int(
        PaymentRefund.objects.filter(
            order=order,
            status__in=(
                PaymentRefund.Status.PENDING,
                PaymentRefund.Status.PROCESSING,
                PaymentRefund.Status.SUCCEEDED,
            ),
            attempt__is_unapplied=False,
        ).aggregate(total=Sum("amount_eur_cents"))["total"]
        or 0
    )
    if int(order.paid_eur_cents) > refund_obligated:
        logger.info(
            "finance.order_cancellation_lost_to_payment order=%s paid=%s refund_obligated=%s",
            order.pk,
            order.paid_eur_cents,
            refund_obligated,
        )
        return order
    order.cancelled_at = timezone.now()
    # Persist the cancellation before recomputing: `_recompute_order_money`
    # saves an explicit field list that does not include `cancelled_at`, so
    # relying on it here would leave the order collectable and let a late
    # provider success fund a Deal that no longer exists.
    order.save(update_fields=["cancelled_at", "updated_at"])
    _release_deposit_credit(order)
    _stop_collecting_attempts(order, reason=reason)
    _recompute_order_money(order)
    return order


@transaction.atomic
def close_order_to_collection(*, order_id: int, reason: str) -> PaymentOrder:
    """Stop an order collecting, without touching its posting-deposit credit.

    `cancel_order` is the pre-funding path: it closes the window *and* hands the
    whole deposit credit back, because the Deal it belonged to no longer exists.
    A Phase 4 settlement is different. The Deal did happen, the money was
    earned or refunded according to a decision, and only the part of the credit
    that is actually being refunded may be released -- `apps.finance.settlement`
    owns that arithmetic.

    What this shares with `cancel_order` is the important half: once the order
    is closed, a provider success that arrives afterwards lands as an unapplied
    payment and is refunded, instead of re-funding a Deal that has been settled.
    """

    order = _order_for_update(order_id)
    if order.cancelled_at is None:
        order.cancelled_at = timezone.now()
        order.save(update_fields=["cancelled_at", "updated_at"])
    _stop_collecting_attempts(order, reason=reason)
    _recompute_order_money(order)
    return order


def _stop_collecting_attempts(order: PaymentOrder, *, reason: str) -> None:
    """End a closed order's open attempts, and settle their checkouts (G1).

    Called under the order lock, once the order no longer collects. Each
    attempt ends now, so nothing funds the order from it. One whose checkout
    was stored may have been handed out, so its close is asked for
    (`_record_close_intent`) and its settle job closes the checkout a payer
    may still hold, recording a payment made through it first, which lands as
    unapplied and is refunded. A payment already settling is left to its own
    outcome, which its settle job follows.
    """

    now = timezone.now()
    ended: list[int] = []
    attempts = (
        PaymentAttempt.objects.select_for_update(no_key=True)
        .filter(order=order, status__in=PaymentAttempt.OPEN_STATUSES)
        .exclude(status=PaymentAttempt.Status.PROCESSING)
    )
    for attempt in attempts:
        attempt.status = PaymentAttempt.Status.CANCELLED
        attempt.failure_code = reason[:64]
        attempt.save(update_fields=["status", "failure_code", "updated_at"])
        if attempt.provider_session_id:
            _record_close_intent(attempt, at=now)
        ended.append(attempt.pk)
    ScheduledJob.objects.filter(
        kind=ScheduledJob.Kind.ATTEMPT_EXPIRY,
        status=ScheduledJob.Status.PENDING,
        payload__attempt_id__in=ended,
    ).update(status=ScheduledJob.Status.CANCELLED, updated_at=now)


def _release_deposit_credit(order: PaymentOrder) -> int:
    """Hand a cancelled order's posting-deposit credit back to the deposit.

    Without this, a sender who paid a deposit, had an offer accepted and then
    missed the payment grace loses the deposit outright: the credit link marks
    it "already credited", so the expiry refund declines to return it and a
    later acceptance declines to re-use it. The money would sit in `deal_funds`
    against a deal that no longer exists.

    Releasing it posts a compensating ledger transaction — the deposit-credit
    move run backwards — and detaches `credit_source`, which makes the deposit
    available again to credit a fresh acceptance on the same request or to be
    refunded when the request expires. The original credit transaction stays on
    the record; nothing is rewritten.
    """

    if order.purpose != PaymentOrder.Purpose.DEAL_BALANCE:
        return 0
    if order.credit_source_id is None:
        return 0
    credited = int(order.credited_eur_cents)
    if credited <= 0:
        order.credit_source = None
        order.save(update_fields=["credit_source", "updated_at"])
        return 0

    deposit_id = order.credit_source_id
    original = LedgerTransaction.objects.filter(
        key=f"deposit_credit:order:{order.pk}"
    ).first()
    boosts = PaymentOrder.objects.filter(deal_id=order.deal_id, purpose=PaymentOrder.Purpose.BOOST)
    ledger.record_correction(
        key=f"deposit_credit_release:order:{order.pk}",
        note=f"Request payments released from cancelled balance #{order.pk}",
        reverses_id=original.pk if original is not None else None,
        legs=[
            ledger.Leg(
                account=LedgerAccount.DEAL_FUNDS,
                amount_eur_cents=credited,
                user_id=order.owner_id,
                order_id=order.pk,
                deal_id=order.deal_id,
                note="Deal funds released on cancellation",
            ),
            *ledger.request_credit_legs(
                deposit_id, list(boosts), credited, order.owner_id, order.deal_id, release=True,
            ),
        ],
    )
    boosts.update(deal_id=None)
    order.credit_source = None
    order.credited_eur_cents = 0
    order.save(update_fields=["credit_source", "credited_eur_cents", "updated_at"])
    logger.info(
        "finance.deposit_credit_released order=%s deposit=%s cents=%s",
        order.pk,
        deposit_id,
        credited,
    )
    return credited


def cancel_deal_balance_orders(*, deal_id: int, reason: str) -> int:
    """Close every live balance obligation for a Deal. Idempotent."""

    # Ascending pk, as the canonical order requires for two rows of the same
    # type. A Deal should only ever carry one live balance order, but two
    # cancellers taking them in opposite orders would deadlock if it ever did.
    order_ids = list(
        PaymentOrder.objects.filter(
            deal_id=deal_id,
            purpose=PaymentOrder.Purpose.DEAL_BALANCE,
            cancelled_at__isnull=True,
        )
        .order_by("pk")
        .values_list("pk", flat=True)
    )
    for order_id in order_ids:
        cancel_order(order_id=order_id, reason=reason)
    return len(order_ids)


# --- guest payment links -----------------------------------------------------


@dataclass(frozen=True, slots=True)
class IssuedGuestLink:
    link: GuestPaymentLink
    token: str
    #: True when issuing this one retired a link the owner had already shared.
    reissued: bool = False
    #: True when no link was issued: the owner was handed the live one again.
    reused: bool = False

    @property
    def url(self) -> str:
        """The shareable address. Opaque token, no internal identifier in it."""

        return guest_payment_url(self.token)


class GuestLinkState:
    """What the owner's "someone else can pay" surface is looking at.

    Derived, never stored: every value follows from the order and its newest
    link, so there is no second copy of the truth to drift.
    """

    NONE = "none"  # never shared, or the last link was used by a payment
    ACTIVE = "active"
    EXPIRED = "expired"
    REVOKED = "revoked"
    PAID = "paid"  # the obligation is settled, by whoever paid it
    CLOSED = "closed"  # no longer collecting, without having been paid


@dataclass(frozen=True, slots=True)
class GuestLinkStatus:
    order: PaymentOrder
    state: str
    #: The newest link, whatever its state. None before the first is issued.
    link: GuestPaymentLink | None
    #: The shareable token, only while the link is live and can be shown.
    token: str | None
    checkout_in_progress: bool
    can_create: bool
    can_revoke: bool

    @property
    def url(self) -> str | None:
        return guest_payment_url(self.token) if self.token else None


def _guest_checkout_open(*, order_id: int, link_id: int) -> bool:
    """A payer holding this link is partway through a hosted checkout.

    An open attempt, or a checkout opened through the link that may still take
    a payment whatever its attempt's status (`LIVE_CHECKOUT`, G1).
    """

    return (
        PaymentAttempt.objects.filter(order_id=order_id, guest_link_id=link_id)
        .filter(Q(status__in=PaymentAttempt.OPEN_STATUSES) | LIVE_CHECKOUT)
        .exists()
    )


def guest_link_status(*, order_id: int, actor_id: int) -> GuestLinkStatus:
    """The owner's read of their guest link. Issues nothing, changes nothing.

    This is what lets the app reopen the sheet on the link it already shared
    rather than replacing it -- the reason the relative's link used to stop
    working the moment the sender looked at it again.
    """

    order = PaymentOrder.objects.get(pk=order_id)
    if order.owner_id != actor_id:
        raise NotAuthorized("Only the order owner may see its payment link.")

    newest = (
        GuestPaymentLink.objects.filter(order=order)
        .order_by("-created_at", "-pk")
        .first()
    )
    payable = order.is_collectable and order.outstanding_eur_cents > 0
    now = timezone.now()
    if not payable:
        state = (
            GuestLinkState.PAID
            if order.status == PaymentOrder.Status.PAID
            else GuestLinkState.CLOSED
        )
    elif newest is None or newest.consumed_at is not None:
        state = GuestLinkState.NONE
    elif newest.revoked_at is not None:
        state = GuestLinkState.REVOKED
    elif newest.expires_at <= now:
        state = GuestLinkState.EXPIRED
    else:
        state = GuestLinkState.ACTIVE

    active = state == GuestLinkState.ACTIVE
    in_progress = active and _guest_checkout_open(
        order_id=order.pk, link_id=newest.pk
    )
    return GuestLinkStatus(
        order=order,
        state=state,
        link=newest,
        token=recover_guest_token(newest) if active else None,
        checkout_in_progress=in_progress,
        can_create=payable and not in_progress and bool(order_payment_options(order, guest_only=True).providers),
        can_revoke=active and not in_progress,
    )


def guest_payment_url(token: str) -> str:
    """Where a guest payer goes. Server-generated, never assembled by a client.

    The path carries the capability token and nothing else -- no order id, no
    request id, no deal id, no party. Someone who receives a forwarded link
    learns that an amount is owed and can pay it; they learn nothing about who
    owes it, to whom, or for what parcel.
    """

    return f"{_public_base_url()}/pay/guest/{token}"


def create_guest_link(
    *,
    order_id: int,
    actor_id: int,
    label: str = "",
    communication_language: str | None = None,
    policy: Phase3Policy | None = None,
    reuse_live: bool = False,
) -> IssuedGuestLink:
    """Issue a single-purpose capability to pay one order.

    The plaintext token is never stored. It is derived from a random seed and
    the application key (`derive_guest_token`), and only its SHA-256 digest is
    what a guest's token is looked up by -- so a database read alone cannot
    reconstruct a working link, and the token never appears in a log line.

    With `reuse_live`, an owner who already has a live link is handed that same
    link again rather than a replacement. That is the sharing flow: opening the
    sheet twice must not break the link a relative is already holding. A live
    link that cannot be shown again (issued before seeds existed, or under a
    rotated key) is replaced exactly as before.

    The *obligation* stays singular throughout. A partial unique index allows
    exactly one live link per order, issuing retires the previous one, and
    `start_checkout` allows exactly one open attempt per order -- so no path
    creates a second competing way to pay. Once the order is paid, every link
    to it stops resolving, because `resolve_guest_link` refuses an order with
    nothing outstanding.

    An open guest checkout blocks replacement: the person the owner already
    sent the link to may be on the provider's page right now, and quietly
    invalidating their session mid-payment is worse than telling the owner to
    wait.
    """

    policy = policy or phase3_policy()
    with transaction.atomic():
        order = _order_for_update(order_id)
        if order.owner_id != actor_id:
            raise NotAuthorized("Only the order owner may invite someone to pay.")
        from apps.accounts.deletion import refuse_leaving

        refuse_leaving(order.owner_id)
        if not order.is_collectable:
            raise OrderNotCollectable(
                "This obligation is no longer collecting payment.",
                order_status=order.status,
            )
        if order.outstanding_eur_cents <= 0:
            raise NothingOutstanding("This order has nothing left to collect.")

        now = timezone.now()
        live = (
            GuestPaymentLink.objects.select_for_update(no_key=True)
            .filter(
                order=order,
                revoked_at__isnull=True,
                consumed_at__isnull=True,
                expires_at__gt=now,
            )
            .first()
        )
        if not order_payment_options(order, policy=policy, guest_only=True, lock=True).providers:
            raise FundingRefused("payment_unavailable", "Third-party payment is not available for this order.")
        if reuse_live and live is not None:
            shown = recover_guest_token(live)
            if shown is not None:
                # An explicit receipt language still applies to the link being
                # re-shared: nothing has been paid with it, so no message owed
                # under the old snapshot is being rewritten.
                if communication_language:
                    from apps.core.languages import normalize_communication_language

                    language = normalize_communication_language(
                        communication_language
                    )
                    if language != live.communication_language:
                        live.communication_language = language
                        live.save(update_fields=["communication_language"])
                return IssuedGuestLink(link=live, token=shown, reused=True)
        if live is not None and _guest_checkout_open(
            order_id=order.pk, link_id=live.pk
        ):
            raise GuestCheckoutInProgress(
                "Someone is paying with the current link right now."
            )

        # Issuing a new link retires the previous one, so exactly one capability
        # is live per order at any moment.
        reissued = bool(
            GuestPaymentLink.objects.filter(
                order=order, revoked_at__isnull=True, consumed_at__isnull=True
            ).update(revoked_at=now)
        )

        seed = secrets.token_urlsafe(GUEST_TOKEN_BYTES)
        token = derive_guest_token(seed)
        from apps.core.languages import normalize_communication_language

        link = GuestPaymentLink.objects.create(
            order=order,
            token_hash=hash_guest_token(token),
            token_seed=seed,
            created_by_id=actor_id,
            label=label[:80],
            communication_language=normalize_communication_language(
                communication_language or getattr(order.owner, "preferred_language", "")
            ),
            expires_at=now + timedelta(seconds=policy.guest_link_ttl_seconds),
        )
    return IssuedGuestLink(link=link, token=token, reissued=reissued)


def find_guest_link(token: str) -> GuestPaymentLink | None:
    if not token or len(token) > 512:
        return None
    return (
        GuestPaymentLink.objects.select_related("order", "order__owner")
        .filter(token_hash=hash_guest_token(token))
        .first()
    )


def resolve_guest_link(token: str) -> GuestPaymentLink:
    """Find a link eligible to start checkout. The write rechecks under the lock."""
    link = find_guest_link(token)
    if link is None:
        raise GuestLinkInvalid("This payment link is not valid.")
    eligibility = next_checkout(
        link.order, available=set(), guest_link=link, attempts=[]
    )
    if isinstance(eligibility.refusal, GuestLinkInvalid):
        raise eligibility.refusal
    return link


def _recheck_guest_link(*, order: PaymentOrder, link_id: int) -> GuestPaymentLink:
    """The guest link read again, under the order lock the caller holds (G1).

    `resolve_guest_link` reads without a lock, so a revocation or a replacement
    can commit between that read and the checkout. Both take this order's lock
    first (`revoke_guest_link`, `create_guest_link`), so with it held this read
    is final: a link stopped before the lock is refused here, and a stop that
    comes after it finds the open checkout and is refused itself. A link pays
    its own order and no other. Every refusal is the same `guest_link_invalid`.
    """

    link = (
        GuestPaymentLink.objects.select_for_update(no_key=True)
        .filter(pk=link_id, order=order)
        .first()
    )
    if link is None:
        raise GuestLinkInvalid("This payment link is not valid.")
    return link


@transaction.atomic
def revoke_guest_link(*, order_id: int, actor_id: int) -> int:
    """Stop the owner's link from starting any new payment.

    Refused while a payer is partway through a checkout on the live link.
    Revoking cannot reach into a hosted session that is already open -- the
    provider would still take that payment and the webhook would still apply
    it -- so allowing it would tell the owner they had stopped something they
    had not.
    """

    order = _order_for_update(order_id)
    if order.owner_id != actor_id:
        raise NotAuthorized("Only the order owner may revoke a payment link.")
    live = (
        GuestPaymentLink.objects.select_for_update(no_key=True)
        .filter(
            order=order,
            revoked_at__isnull=True,
            consumed_at__isnull=True,
            expires_at__gt=timezone.now(),
        )
        .first()
    )
    if live is not None and _guest_checkout_open(order_id=order.pk, link_id=live.pk):
        raise GuestCheckoutInProgress(
            "Someone is paying with this link right now, so it cannot be revoked."
        )
    return GuestPaymentLink.objects.filter(
        order=order, revoked_at__isnull=True, consumed_at__isnull=True
    ).update(revoked_at=timezone.now())


def guest_receipt_email_required() -> bool:
    """A guest checkout needs a receipt address only when Waçla sends email."""

    return bool(getattr(settings, "TRANSACTIONAL_EMAIL_ENABLED", False))


def guest_payment_view(link: GuestPaymentLink, *, policy: Phase3Policy | None = None) -> dict:
    """The entire payload a guest is entitled to see.

    Amount, currency, a generic description and an expiry. No sender, no
    traveler, no recipient, no addresses, no parcel, no deal, no order id.
    """

    order = link.order
    # A guest never resumes a checkout, so the neutral state needs no rail lookup.
    upcoming = next_checkout(order, available=set(), guest_link=link)
    if upcoming.state in ("paid", "inactive"):
        return {"checkout_state": upcoming.state}
    providers = order_payment_options(order, guest_only=True, policy=policy).providers
    return {
        **({"payment_options_reason": "payment_unavailable"} if not providers else {}),
        "amount_eur_cents": order.outstanding_eur_cents,
        "currency": "EUR",
        "purpose": order.purpose,
        "description": _checkout_description(order),
        "expires_at": link.expires_at.isoformat(),
        # Whether the payer is asked for an email. It exists for one reason:
        # Waçla's own receipt, failure and refund messages to someone with no
        # account. With transactional email off none of those is ever sent, so
        # asking would be collecting an address for nothing -- the checkout
        # serializer applies the same rule, so the two cannot disagree.
        "receipt_email_required": guest_receipt_email_required(),
        # Guest rails carry the same settlement preview as the signed-in
        # screen. Chargily reports `supports_guest_payment = False`, so it is
        # filtered out here rather than offered and refused at the tap.
        "providers": providers,
        # "in_progress" while a tap would be told a payment is under way, so
        # the page offers to check again rather than a button the server
        # would refuse (G1). Nothing about who is paying.
        "checkout_state": upcoming.state,
    }


# --- payouts -----------------------------------------------------------------


@transaction.atomic
def complete_manual_payout(
    *,
    payout_id: int,
    admin_actor_id: int,
    payout_currency: str,
    payout_amount_minor: int,
    reference: str,
    fx_rate_micros: int | None = None,
    receipt_url: str = "",
    notes: str = "",
) -> Payout:
    """Refuse staff-supplied payout economics at the old completion entry point."""
    payout = Payout.objects.select_for_update(no_key=True).get(pk=payout_id)
    from .mode_safety import require_object_mode

    require_object_mode(payout.provider_mode)
    if payout.status == Payout.Status.PAID and not payout.snapshot_version:
        return payout
    raise PayoutNotReleasable(
        "Settlement requires a frozen payout instruction and reviewed receipt.",
        payout_status=payout.status,
    )


# --- durable scheduling ------------------------------------------------------


def schedule_job(
    *,
    kind: str,
    key: str,
    run_at: datetime,
    payload: dict | None = None,
    max_attempts: int = 8,
    reactivate_failed: bool = False,
) -> ScheduledJob:
    """Record a delayed obligation in the database. Idempotent on `key`.

    Redis is never the record. If this row exists the work will eventually run,
    across process restarts, Redis flushes and worker crashes; if it does not,
    the work was never promised.
    """

    job, created = ScheduledJob.objects.get_or_create(
        key=key,
        defaults={
            "kind": kind,
            "run_at": run_at,
            "payload": payload or {},
            "max_attempts": max_attempts,
        },
    )
    if not created and reactivate_failed and job.status == ScheduledJob.Status.FAILED:
        job.status = ScheduledJob.Status.PENDING
        job.run_at = run_at
        job.attempts = 0
        job.locked_at = None
        job.locked_by = ""
        job.completed_at = None
        job.resolution = ""
        job.resolved_at = None
        job.resolved_by = None
        job.resolution_reason = ""
        job.save(
            update_fields=[
                "status",
                "run_at",
                "attempts",
                "locked_at",
                "locked_by",
                "completed_at",
                "resolution",
                "resolved_at",
                "resolved_by",
                "resolution_reason",
                "updated_at",
            ]
        )
    elif (
        not created
        and job.status == ScheduledJob.Status.PENDING
        and job.run_at != run_at
    ):
        # A rescheduled obligation (e.g. the deadline moved) keeps its identity.
        job.run_at = run_at
        job.save(update_fields=["run_at", "updated_at"])
    return job


def chargily_display(*, amount_eur_cents: int, policy: Phase3Policy) -> dict:
    """The Chargily figures a checkout screen must show, computed server-side.

    Canonical EUR, the DZD that will actually be charged, and the exact rate.
    The client renders these; it never derives them and never sends them back.
    """

    rate_micros = policy.chargily.eur_dzd_rate_micros
    return {
        "canonical_currency": "EUR",
        "canonical_amount_eur_cents": amount_eur_cents,
        "payment_currency": "DZD",
        "payment_amount_dzd": convert_eur_cents(
            amount_eur_cents, to_currency="DZD", rate_micros=rate_micros
        ),
        "eur_dzd_rate": format_rate(rate_micros),
        "eur_dzd_rate_micros": rate_micros,
        "rate_settings_version": policy.settings_version.version,
    }
