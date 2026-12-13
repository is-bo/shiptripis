"""Read contracts for the V1 payment API.

Two rules shape every serializer here.

**The client computes nothing.** Deposits, outstanding balances, FX, commission,
sender totals, refund amounts and payout eligibility are all pre-computed
fields. There is no arithmetic left for Flutter to get wrong or to disagree
with the server about.

**Provider internals stay internal.** A party sees the state of their own
payment and the URL they must visit. They do not see idempotency keys, raw
provider payloads, webhook metadata, guest token hashes or another user's
attempt. The guest sees less again — see `GuestPaymentSerializer`.
"""

from __future__ import annotations

from rest_framework import serializers

from apps.accounts.terms import TERMS_REQUIRED
from apps.core.languages import CommunicationLanguage
from apps.parcels import tracking

from .models import (
    PaymentAttempt,
    PaymentOrder,
    PaymentProvider,
    PaymentRefund,
    Payout,
    TravelerPayoutMethod,
)
from .money import format_minor, format_rate


class PaymentAttemptSerializer(serializers.ModelSerializer):
    """One attempt in an order's history, as the order owner may see it.

    Never a checkout URL. A URL in the history would let the owner pay a
    checkout that is being replaced, or open a guest's own checkout with the
    receipt address it carries. A checkout is handed out only by the checkout
    endpoint, which decides whether it may be (G1).
    """

    payment_amount = serializers.SerializerMethodField()
    eur_dzd_rate = serializers.SerializerMethodField()
    is_guest_payment = serializers.SerializerMethodField()

    class Meta:
        model = PaymentAttempt
        fields = (
            "id",
            "provider",
            "status",
            "amount_eur_cents",
            "payment_currency",
            "provider_amount_minor",
            "provider_amount_exponent",
            "payment_amount",
            "fx_rate_micros",
            "eur_dzd_rate",
            "failure_code",
            "is_guest_payment",
            "expires_at",
            "succeeded_at",
            "created_at",
        )
        read_only_fields = fields

    def get_payment_amount(self, obj: PaymentAttempt) -> str:
        return format_minor(
            obj.provider_amount_minor, exponent=obj.provider_amount_exponent
        )

    def get_eur_dzd_rate(self, obj: PaymentAttempt) -> str | None:
        return format_rate(obj.fx_rate_micros) if obj.fx_rate_micros else None

    def get_is_guest_payment(self, obj: PaymentAttempt) -> bool:
        return obj.guest_link_id is not None


class CheckoutAttemptSerializer(PaymentAttemptSerializer):
    """The attempt the checkout endpoint just opened or handed back to its payer."""

    class Meta(PaymentAttemptSerializer.Meta):
        fields = (*PaymentAttemptSerializer.Meta.fields, "checkout_url")
        read_only_fields = fields

class PaymentRefundSerializer(serializers.ModelSerializer):
    class Meta:
        model = PaymentRefund
        fields = (
            "id",
            "amount_eur_cents",
            "provider",
            "reason",
            "status",
            "failure_code",
            "succeeded_at",
            "created_at",
        )
        read_only_fields = fields


def payment_settlement_payload(order: PaymentOrder) -> dict:
    """What actually happened to this obligation, in one block.

    J2 freezes this so J3 can build a real confirmation screen without asking
    the server four more questions or doing arithmetic of its own. Every value
    is server-computed and privacy-safe:

    * `is_settled` is the authoritative answer to "did it go through" -- the
      reconciled order status, never a client's return from a checkout page.
    * `deposit_credited_eur_cents` is what a posting deposit discharged, so the
      screen can say "your deposit covered this much" instead of looking like a
      second charge.
    * `paid_by` says `guest` or `self` without naming the guest. Who paid is the
      owner's business; the guest's email is not, and never appears here.
    * `next_step` is the one thing the sender does next, named by the server
      because the server is what knows whether a Deal is now funded.
    * `last_payment_eur_cents` / `last_paid_by` describe the most recent
      applied payment alone (J7D). `paid_eur_cents` is cumulative, so a result
      screen that wants to say "you just paid €X" -- or "someone else paid €X
      for this payment" -- needs the one payment, not the running total. Same
      privacy rule as `paid_by`: who, never which guest.
    """

    # `all()` so a prefetched order answers from its cache and an un-prefetched
    # one costs exactly one query; the narrowing is done here either way.
    applied = [
        attempt
        for attempt in order.attempts.all()
        if attempt.status == PaymentAttempt.Status.SUCCEEDED
        and not attempt.is_unapplied
    ]
    guest_paid = any(attempt.guest_link_id is not None for attempt in applied)
    # Newest applied payment. Ordered here rather than trusting the prefetch,
    # which some callers order by creation and others do not order at all.
    last = max(
        applied,
        key=lambda attempt: (
            attempt.succeeded_at or attempt.created_at,
            attempt.pk,
        ),
        default=None,
    )
    settled = order.status in (
        PaymentOrder.Status.PAID,
        PaymentOrder.Status.REFUND_PENDING,
        PaymentOrder.Status.PARTIALLY_REFUNDED,
        PaymentOrder.Status.REFUNDED,
    )
    if order.purpose == PaymentOrder.Purpose.POSTING_DEPOSIT:
        next_step = "await_offers" if settled else "pay_posting_deposit"
    else:
        next_step = "await_pickup" if settled else "pay_deal_balance"
    return {
        "is_settled": settled,
        "purpose": order.purpose,
        "currency": "EUR",
        "amount_eur_cents": int(order.amount_eur_cents),
        "paid_eur_cents": int(order.paid_eur_cents),
        "deposit_credited_eur_cents": int(order.credited_eur_cents),
        "remaining_eur_cents": order.outstanding_eur_cents,
        "refunded_eur_cents": int(order.refunded_eur_cents),
        "deal_id": order.deal_id,
        "delivery_request_id": order.delivery_request_id,
        "paid_by": ("guest" if guest_paid else "self") if applied else None,
        "last_payment_eur_cents": (
            int(last.amount_eur_cents) if last is not None else None
        ),
        "last_paid_by": (
            ("guest" if last.guest_link_id is not None else "self")
            if last is not None
            else None
        ),
        "next_step": next_step,
        "paid_at": order.paid_at,
    }


def deposit_credit_payload(order: PaymentOrder) -> dict:
    """What the credited deposit was, and how much of it this order needed.

    ``deposit_credit_kind`` is ``fee`` when the credited capture settles in a
    currency the Deal's traveler does not accept: that money paid Wassla's
    commission, not the traveler's price. It is ``price`` when it funds the
    price itself, and empty when this order carries no credit.

    ``deposit_unused_eur_cents`` is the paid deposit that neither this credit
    nor a refund has accounted for — the sum returned to the sender once the
    Deal is funded.
    """

    empty = {
        "deposit_credit_kind": "",
        "deposit_currency": "",
        "deposit_unused_eur_cents": 0,
    }
    if (
        order.purpose != PaymentOrder.Purpose.DEAL_BALANCE
        or order.credit_source_id is None
        or int(order.credited_eur_cents) <= 0
    ):
        return empty
    from .services import uncredited_deposit_cents

    deposit = order.credit_source
    capture = (
        PaymentAttempt.objects.filter(
            order_id=deposit.pk,
            status=PaymentAttempt.Status.SUCCEEDED,
            is_unapplied=False,
        )
        .order_by("succeeded_at", "pk")
        .first()
    )
    if capture is None:
        return empty
    currencies = set(
        TravelerPayoutMethod.objects.filter(
            traveler_id=order.deal.traveler_id, enabled=True
        ).values_list("currency", flat=True)
    )
    return {
        "deposit_credit_kind": (
            "price" if capture.payment_currency in currencies else "fee"
        ),
        "deposit_currency": capture.payment_currency,
        "deposit_unused_eur_cents": max(0, uncredited_deposit_cents(deposit, order.credited_eur_cents)),
    }


class DepositCreditFieldsMixin:
    """The three deposit-credit questions the phone asks of a balance order.

    The fields themselves are declared on each serializer that uses this
    mixin: a plain class's declared fields are not collected by DRF. The
    payload is computed once per object even when a list renders all three fields.
    """

    def _deposit_credit(self, obj: PaymentOrder) -> dict:
        cache = self.__dict__.setdefault("_deposit_credit_cache", {})
        if obj.pk not in cache:
            cache[obj.pk] = deposit_credit_payload(obj)
        return cache[obj.pk]

    def get_deposit_credit_kind(self, obj: PaymentOrder) -> str:
        return self._deposit_credit(obj)["deposit_credit_kind"]

    def get_deposit_currency(self, obj: PaymentOrder) -> str:
        return self._deposit_credit(obj)["deposit_currency"]

    def get_deposit_unused_eur_cents(self, obj: PaymentOrder) -> int:
        return self._deposit_credit(obj)["deposit_unused_eur_cents"]


class PaymentOrderSerializer(DepositCreditFieldsMixin, serializers.ModelSerializer):
    """The owner's view of one obligation.

    `outstanding_eur_cents` is the number a checkout will charge, already net of
    any posting-deposit credit. The client renders it; it never derives it.
    """

    outstanding_eur_cents = serializers.IntegerField(read_only=True)
    deposit_credit_eur_cents = serializers.IntegerField(
        source="credited_eur_cents", read_only=True
    )
    deposit_credit_kind = serializers.SerializerMethodField()
    deposit_currency = serializers.SerializerMethodField()
    deposit_unused_eur_cents = serializers.SerializerMethodField()
    attempts = PaymentAttemptSerializer(many=True, read_only=True)
    refunds = PaymentRefundSerializer(many=True, read_only=True)
    deal_id = serializers.IntegerField(read_only=True)
    delivery_request_id = serializers.IntegerField(read_only=True)
    tracking_number = serializers.CharField(read_only=True)
    settlement = serializers.SerializerMethodField()

    class Meta:
        model = PaymentOrder
        fields = (
            "public_reference",
            "purpose",
            "status",
            "currency",
            "amount_eur_cents",
            "deposit_credit_eur_cents",
            "deposit_credit_kind",
            "deposit_currency",
            "deposit_unused_eur_cents",
            "paid_eur_cents",
            "refunded_eur_cents",
            "outstanding_eur_cents",
            "deal_id",
            "delivery_request_id",
            "tracking_number",
            "paid_at",
            "created_at",
            "attempts",
            "refunds",
            "settlement",
        )
        read_only_fields = fields

    def get_settlement(self, obj: PaymentOrder) -> dict:
        return payment_settlement_payload(obj)


class PaymentOrderSummarySerializer(
    DepositCreditFieldsMixin, serializers.ModelSerializer
):
    """The list form: state and money, without the attempt/refund history."""

    outstanding_eur_cents = serializers.IntegerField(read_only=True)
    deposit_credit_eur_cents = serializers.IntegerField(
        source="credited_eur_cents", read_only=True
    )
    deposit_credit_kind = serializers.SerializerMethodField()
    deposit_currency = serializers.SerializerMethodField()
    deposit_unused_eur_cents = serializers.SerializerMethodField()
    deal_id = serializers.IntegerField(read_only=True)
    delivery_request_id = serializers.IntegerField(read_only=True)
    tracking_number = serializers.CharField(read_only=True)

    class Meta:
        model = PaymentOrder
        fields = (
            "public_reference",
            "purpose",
            "status",
            "currency",
            "amount_eur_cents",
            "deposit_credit_eur_cents",
            "deposit_credit_kind",
            "deposit_currency",
            "deposit_unused_eur_cents",
            "paid_eur_cents",
            "refunded_eur_cents",
            "outstanding_eur_cents",
            "deal_id",
            "delivery_request_id",
            "tracking_number",
            "paid_at",
            "created_at",
        )
        read_only_fields = fields


class PayoutSerializer(serializers.ModelSerializer):
    """What a traveler may see about their own earnings.

    Deliberately excludes the admin actor, the internal notes and the provider
    payout id. `status` plus `eligible_at` is the whole story a traveler needs:
    Phase 3 always answers `not_eligible`, because release is Phase 4's gate.
    """

    deal_id = serializers.IntegerField(read_only=True)
    tracking_number = serializers.SerializerMethodField()
    payout_amount = serializers.SerializerMethodField()
    mobile = serializers.SerializerMethodField()
    reference = serializers.UUIDField(source="public_reference", read_only=True)

    class Meta:
        model = Payout
        fields = (
            "id",
            "deal_id",
            "tracking_number",
            "amount_eur_cents",
            "method",
            "status",
            "eligible_at",
            "scheduled_for",
            "payout_currency",
            "payout_amount",
            "reference",
            "paid_at",
            "created_at",
            "mobile",
        )
        read_only_fields = fields

    def get_tracking_number(self, obj: Payout) -> str:
        return tracking.for_deal(obj.deal)

    def get_mobile(self, obj):
        from .payout_mobile import payout_status

        return payout_status(obj, context=self.context.get("payout_page"))

    def get_payout_amount(self, obj: Payout) -> str | None:
        if obj.payout_amount_minor is None or obj.payout_amount_exponent is None:
            return None
        return format_minor(
            obj.payout_amount_minor, exponent=obj.payout_amount_exponent
        )


class GuestPaymentSerializer(serializers.Serializer):
    """Everything a third-party payer is entitled to see. Nothing else.

    No sender, no traveler, no recipient, no addresses, no parcel, no deal, no
    order id. Paying does not make the guest a party, so the payload never
    describes one.
    """

    amount_eur_cents = serializers.IntegerField(read_only=True)
    currency = serializers.CharField(read_only=True)
    description = serializers.CharField(read_only=True)
    expires_at = serializers.CharField(read_only=True)
    providers = serializers.ListField(read_only=True)


# --- write contracts ---------------------------------------------------------


class CheckoutCreateSerializer(serializers.Serializer):
    """The client chooses a rail. It never supplies an amount, rate or currency.

    Any attempt to pass an amount is rejected outright rather than ignored, so a
    tampering client gets a clear 400 instead of believing it set the price.
    """

    provider = serializers.ChoiceField(choices=PaymentProvider.choices)
    restart = serializers.BooleanField(required=False, default=False)

    _FORBIDDEN = (
        "amount",
        "amount_eur_cents",
        "amount_minor",
        "currency",
        "payment_currency",
        "fx_rate",
        "fx_rate_micros",
        "eur_dzd_rate",
        "provider_amount_minor",
        "total",
    )

    def validate(self, attrs):
        supplied = set(getattr(self, "initial_data", {}) or {})
        offending = sorted(supplied.intersection(self._FORBIDDEN))
        if offending:
            raise serializers.ValidationError(
                {
                    "code": "client_supplied_amount_rejected",
                    "detail": (
                        "Payment amounts, currencies and exchange rates are "
                        "server-calculated."
                    ),
                    "rejected_fields": offending,
                }
            )
        return attrs


class PostingDepositCreateSerializer(serializers.Serializer):
    """Optionally, the deposit the sender chose for themselves.

    One integer or nothing. Omitting it accepts the server's recommendation;
    supplying it is a choice the server then bounds -- below by the configured
    floor, above by the obligation the deposit is being paid against. Neither
    bound is expressed here, because both are properties of the request and the
    active settings revision rather than of the wire format.
    """

    amount_eur_cents = serializers.IntegerField(
        required=False,
        min_value=1,
        max_value=100_000_000,
    )


class GuestLinkCreateSerializer(serializers.Serializer):
    label = serializers.CharField(
        required=False, allow_blank=True, max_length=80
    )
    communication_language = serializers.ChoiceField(
        choices=CommunicationLanguage.choices,
        required=False,
    )


class GuestCheckoutCreateSerializer(CheckoutCreateSerializer):
    """A guest identifies only the mailbox that should receive their receipt.

    Email is collected by ShipTrip before redirecting to a hosted provider so
    every enabled rail has the same durable receipt path. It grants no account
    or Deal authority and is never included in a guest read response.
    """

    # A guest never restarts: the open checkout is the member owner's.
    restart = None
    email = serializers.EmailField(
        max_length=254,
        required=False,
        allow_blank=True,
        default="",
    )
    #: The ticked box "I am 18 or older and accept the Terms" (`apps.accounts.terms`).
    accept_terms = serializers.BooleanField()

    def validate_accept_terms(self, value: bool) -> bool:
        if value is not True:
            raise serializers.ValidationError(
                "Confirm you are 18 or older and accept the Terms.", code=TERMS_REQUIRED
            )
        return value

    def validate(self, attrs: dict) -> dict:
        attrs = super().validate(attrs)
        from .services import guest_receipt_email_required

        if guest_receipt_email_required() and not attrs.get("email"):
            raise serializers.ValidationError(
                {"email": "An email address is required for the payment receipt."}
            )
        return attrs


class ManualPayoutCompleteSerializer(serializers.Serializer):
    """Admin-only settlement record. Every field is audit evidence."""

    payout_currency = serializers.CharField(max_length=3)
    payout_amount_minor = serializers.IntegerField(min_value=1)
    reference = serializers.CharField(max_length=128)
    fx_rate_micros = serializers.IntegerField(
        required=False, allow_null=True, min_value=1
    )
    receipt_url = serializers.URLField(required=False, allow_blank=True)
    notes = serializers.CharField(
        required=False, allow_blank=True, max_length=2000
    )


class _RefundRequestIDField(serializers.UUIDField):
    def to_internal_value(self, data):
        # DRF otherwise treats JSON true and 1 as the same valid UUID.
        if isinstance(data, int):
            self.fail("invalid", value=data)
        return super().to_internal_value(data)


class RefundRequestSerializer(serializers.Serializer):
    """Admin-only refund request against one attempt."""

    attempt_id = serializers.IntegerField(min_value=1)
    amount_eur_cents = serializers.IntegerField(min_value=1)
    reason = serializers.ChoiceField(choices=PaymentRefund.STAFF_REASONS)
    request_id = _RefundRequestIDField()


class ManualRefundSettleSerializer(serializers.Serializer):
    """Admin-only record that an operator sent a refund by hand.

    The path for a rail with no refund API. Every field is audit evidence, and
    the reference is required by a database constraint as well as here.
    """

    settled_amount_minor = serializers.IntegerField(min_value=1)
    settlement_reference = serializers.CharField(max_length=128)
    settlement_note = serializers.CharField(
        required=False, allow_blank=True, max_length=255
    )
