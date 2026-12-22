"""The fixed price a sender sees before and after posting (FP, 2026-12-17).

    POST /api/parcels/pricing-quote     price a draft, before anything is saved
    GET  /api/parcels/<id>/pricing      one request's money picture

The draft endpoint prices the fields the posting form has already collected,
without writing a row, so the sender sees what they will pay before posting.
The per-request endpoint answers from the price frozen on the posting payment,
never a recomputation: a later settings change cannot restate what a sender
paid. It carries the price, the Boost, what is paid and what the sender may
still do, and deliberately not internal accounting.
"""

from __future__ import annotations

from decimal import Decimal

from django.db.models import Sum
from django.shortcuts import get_object_or_404
from rest_framework import serializers, status
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle, UserRateThrottle
from rest_framework.views import APIView

from apps.core.business_settings import NoActiveBusinessSettings
from apps.core.phase4_policy import InvalidPhase4Policy
from apps.finance.models import PaymentAttempt, PaymentOrder, PaymentRefund
from apps.finance.policy import InvalidPaymentPolicy
from apps.finance.services import FinanceError, posting_price_payload
from apps.locations.models import Place
from apps.matching.policy import InvalidPhase2Policy
from apps.matching.posting_pricing import draft_request, quote_posting_price
from apps.matching.pricing import PricingError
from apps.matching.request_economics import saved_request_terms

from .approval import selected_flag
from .models import DeliveryRequest
from .products import ProductsField, declare_products

PRICING_FAILURES = (
    PricingError,
    NoActiveBusinessSettings,
    InvalidPhase2Policy,
    InvalidPhase4Policy,
    InvalidPaymentPolicy,
    FinanceError,
)


def _pricing_error_response(exc: Exception) -> Response:
    code = getattr(exc, "code", None) or "pricing_unavailable"
    details = getattr(exc, "details", None)
    payload = {"code": code, "detail": str(exc)}
    if callable(details):
        payload.update(details())
    unavailable = isinstance(
        exc,
        (
            NoActiveBusinessSettings,
            InvalidPhase2Policy,
            InvalidPhase4Policy,
            InvalidPaymentPolicy,
        ),
    )
    return Response(
        payload,
        status=(
            status.HTTP_503_SERVICE_UNAVAILABLE
            if unavailable
            else status.HTTP_409_CONFLICT
        ),
    )


class PricingQuoteDraftSerializer(serializers.Serializer):
    """The posting form's own fields, priced without saving anything.

    Deliberately a subset of the create contract rather than a parallel one:
    every field here is a field the sender has already filled in by the time a
    price has to appear on screen.
    """

    pickup_place_id = serializers.PrimaryKeyRelatedField(
        queryset=Place.objects.filter(active=True)
    )
    delivery_place_id = serializers.PrimaryKeyRelatedField(
        queryset=Place.objects.filter(active=True)
    )
    products = ProductsField()
    length_cm = serializers.DecimalField(
        max_digits=6,
        decimal_places=2,
        min_value=Decimal("0.01"),
        max_value=Decimal("500.00"),
        required=False,
        allow_null=True,
    )
    width_cm = serializers.DecimalField(
        max_digits=6,
        decimal_places=2,
        min_value=Decimal("0.01"),
        max_value=Decimal("500.00"),
        required=False,
        allow_null=True,
    )
    height_cm = serializers.DecimalField(
        max_digits=6,
        decimal_places=2,
        min_value=Decimal("0.01"),
        max_value=Decimal("500.00"),
        required=False,
        allow_null=True,
    )
    ready_window_end = serializers.DateTimeField()
    deadline_at = serializers.DateTimeField()
    declaration = None

    def validate(self, attrs: dict) -> dict:
        unexpected = set(self.initial_data) - set(self.fields)
        if unexpected:
            raise serializers.ValidationError(
                {
                    field: "This field is not accepted by the V1 delivery contract."
                    for field in sorted(unexpected)
                }
            )
        self.declaration = declare_products(
            products=attrs["products"],
            attrs=attrs,
            delivery_place=attrs["delivery_place_id"],
            lock=False,
        )
        if attrs["ready_window_end"] > attrs["deadline_at"]:
            raise serializers.ValidationError(
                {"deadline_at": "Deadline must be at or after the ready window end."}
            )
        return attrs


def _boost_block(delivery_request) -> dict:
    """The Boost, its commission, and the reward a traveler is actually offered.

    `total_offered_reward_eur_cents` is the number a traveler should see: the
    base reward plus the whole Boost, because under J2 the Boost goes to them
    intact and ShipTrip's commission on it is charged to the sender on top.
    Computing it here rather than in the client is the point of the field.
    """

    from apps.boosts.services import _request_policy, boost_policy_payload, calculate_boost_reward

    policy = _request_policy(delivery_request)
    amount_eur_cents = delivery_request.boost_eur_cents
    base_reward_eur_cents = delivery_request.traveler_reward_eur_cents
    reward = calculate_boost_reward(
        amount_eur_cents=int(amount_eur_cents or 0), policy=policy
    )
    block = {**reward.as_dict(), "policy": boost_policy_payload(policy)}
    if base_reward_eur_cents is not None:
        block["base_reward_eur_cents"] = int(base_reward_eur_cents)
        block["total_offered_reward_eur_cents"] = int(base_reward_eur_cents) + int(
            reward.amount_eur_cents
        )
    return block


class PricingQuoteDraftView(APIView):
    """Price a request the sender has not posted yet."""

    permission_classes = (IsAuthenticated,)
    throttle_classes = (UserRateThrottle, ScopedRateThrottle)
    throttle_scope = "matching_discovery"

    def post(self, request: Request) -> Response:
        serializer = PricingQuoteDraftSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        try:
            draft = draft_request(
                pickup_place=data["pickup_place_id"],
                delivery_place=data["delivery_place_id"],
                actual_weight_kg=serializer.declaration.facts.weight_kg,
                length_cm=data.get("length_cm"),
                width_cm=data.get("width_cm"),
                height_cm=data.get("height_cm"),
                ready_window_end=data["ready_window_end"],
                deadline_at=data["deadline_at"],
            )
            payload = quote_posting_price(delivery_request=draft).as_dict()
        except PRICING_FAILURES as exc:
            return _pricing_error_response(exc)
        payload["requires_approval"] = serializer.declaration.requires_approval
        return Response(payload)


class RequestPricingView(APIView):
    """One request's whole money picture: price, Boost, payment, choices.

    Owner only. What a sender paid, and what they still owe, is not something
    other users read off their request.
    """

    permission_classes = (IsAuthenticated,)

    def get(self, request: Request, pk: int) -> Response:
        delivery_request = get_object_or_404(
            DeliveryRequest.objects.select_related(
                "pickup_place", "delivery_place", "pickup_location", "delivery_location"
            ),
            pk=pk,
        )
        if delivery_request.sender_id != request.user.id:
            return Response(
                {
                    "code": "not_authorized",
                    "detail": "Only the sender may see this request's pricing.",
                },
                status=status.HTTP_403_FORBIDDEN,
            )
        order = (
            PaymentOrder.objects.filter(
                delivery_request_id=delivery_request.pk,
                purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            )
            .exclude(status=PaymentOrder.Status.CANCELLED)
            .first()
        )
        price = posting_price_payload(order) if order is not None else {}
        try:
            payload = {
                "price": price,
                "boost": _boost_block(delivery_request),
                "chosen_terms": saved_request_terms(
                    delivery_request, chosen_economics=price.get("economics")
                ),
            }
        except PRICING_FAILURES as exc:
            return _pricing_error_response(exc)
        deadline_passed = _deadline_passed(delivery_request)
        payload["payment"] = _payment_block(order, delivery_request)
        payload["delivery_request_id"] = delivery_request.pk
        payload["request_status"] = delivery_request.status
        payload["requires_approval"] = (
            selected_flag(delivery_request)
            if delivery_request.status == DeliveryRequest.Status.AWAITING_DEPOSIT
            else delivery_request.requires_approval
        )
        payload["deadline_passed"] = deadline_passed
        payload["auto_refund_at"] = (
            _auto_refund_at(delivery_request) if deadline_passed else None
        )
        payload["actions"] = _permitted_actions(
            delivery_request, deadline_passed=deadline_passed
        )
        return Response(payload)


def _payment_block(order: PaymentOrder | None, delivery_request: DeliveryRequest) -> dict | None:
    """Gross captures and, while unmatched, what would actually go back."""

    if order is None:
        return None
    captures = PaymentAttempt.objects.filter(
        order__delivery_request_id=delivery_request.pk, order__owner_id=delivery_request.sender_id,
        order__purpose__in=(PaymentOrder.Purpose.POSTING_DEPOSIT, PaymentOrder.Purpose.BOOST),
        status=PaymentAttempt.Status.SUCCEEDED, is_unapplied=False,
    )
    boosts = captures.filter(order__purpose=PaymentOrder.Purpose.BOOST).aggregate(
        total=Sum("amount_eur_cents")
    )["total"] or 0
    refundable = {}
    if delivery_request.status in (
        delivery_request.Status.OPEN,
        delivery_request.Status.PENDING_APPROVAL,
    ):
        totals = captures.values("payment_currency").order_by().annotate(
            cents=Sum("amount_eur_cents"), minor=Sum("provider_amount_minor")
        )
        if len(totals) == 1:
            paid = totals[0]
            returned = PaymentRefund.objects.filter(attempt__in=captures).exclude(
                status=PaymentRefund.Status.FAILED
            ).aggregate(cents=Sum("amount_eur_cents"), minor=Sum("provider_amount_minor"))
            refundable = {
                "refundable_eur_cents": paid["cents"] - (returned["cents"] or 0),
                "refundable_amount_minor": paid["minor"] - (returned["minor"] or 0),
                "refundable_currency": paid["payment_currency"],
            }
    return {
        **refundable,
        "public_reference": str(order.public_reference),
        "currency": "EUR",
        "amount_eur_cents": int(order.amount_eur_cents) + boosts,
        "paid_eur_cents": int(order.paid_eur_cents) + boosts,
        "outstanding_eur_cents": order.outstanding_eur_cents,
        "order_status": order.status,
    }


def _deadline_passed(delivery_request: DeliveryRequest) -> bool:
    """An open or awaiting-approval request past its deadline: choice is due."""

    from django.utils import timezone

    return (
        delivery_request.status
        in (DeliveryRequest.Status.OPEN, DeliveryRequest.Status.PENDING_APPROVAL)
        and delivery_request.deadline_at is not None
        and delivery_request.deadline_at <= timezone.now()
    )


def _auto_refund_at(delivery_request: DeliveryRequest):
    """When the full refund happens by itself if the sender chooses nothing."""

    from apps.finance.jobs import EXPIRED_REQUEST_CHOICE_WINDOW

    return delivery_request.deadline_at + EXPIRED_REQUEST_CHOICE_WINDOW


def _permitted_actions(delivery_request: DeliveryRequest, *, deadline_passed: bool) -> dict:
    """What the sender may still do. Server-decided, so no client guesses it."""

    from apps.boosts.services import PRE_COMMITMENT_STATUSES

    status = delivery_request.status
    return {
        "can_pay": status == DeliveryRequest.Status.AWAITING_DEPOSIT,
        "can_edit_boost": (
            status == DeliveryRequest.Status.OPEN
            and not deadline_passed
            and delivery_request.hidden_at is None
        ),
        "can_extend_deadline": deadline_passed,
        "can_cancel": (
            status in PRE_COMMITMENT_STATUSES
            or status == DeliveryRequest.Status.PENDING_APPROVAL
        ),
    }
