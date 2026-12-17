"""The fixed price of a request, set once at posting (FP, 2026-12-17).

The sender pays one fixed amount, the same formula for every route, before the
request is posted (owner decision of 2026-12-16). At posting time no journey
exists, so the formula of `apps.matching.pricing` is fed the straight-line
distance between the request's own catalogue places, no detour, and the slack
between the end of the pickup window and the deadline for urgency.

The traveler's reward is the formula's *suggested* price for that estimate:
Wassla's minimum times the recommendation multiplier, plus the short-deadline
amount, rounded up to the price step. The multiplier is what pays for the
traveler's real detour, which nobody knows yet. Wassla's fee is added on top.

The result is frozen on the posting payment order and never recomputed: every
offer for the request carries exactly these numbers (`apps.finance.services.
posting_payment_economics`).
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from decimal import Decimal

from django.utils import timezone

from apps.core.business_settings import calculate_offer_economics
from apps.core.models import BusinessSettingsVersion

from .policy import Phase2Policy
from .pricing import PricingError, calculate_pricing_quote


@dataclass(frozen=True, slots=True)
class RouteEstimate:
    """The journey-free route figure a posting-time price is built on."""

    distance_meters: int
    method: str


def estimate_request_route(delivery_request) -> RouteEstimate:
    """Great-circle distance between the request's catalogue places.

    Every launch-country catalogue city carries coordinates (the release-data
    test enforces it); a preferred pin is optional operational data, never a
    pricing identity. An endpoint without coordinates is a crash guard only:
    the distance is zero, which lands the estimate on the global pricing floor
    rather than leaving a sender unable to post at all.
    """

    pickup = delivery_request.pickup_place
    dropoff = delivery_request.delivery_place
    method = "posting_estimate:canonical_place_great_circle"
    if pickup is None or dropoff is None:
        raise PricingError("A V1 delivery request needs both route endpoints.")

    if (
        pickup.latitude is not None
        and pickup.longitude is not None
        and dropoff.latitude is not None
        and dropoff.longitude is not None
    ):
        from apps.routing.geometry import GeoPoint, haversine_meters

        meters = int(
            haversine_meters(
                GeoPoint(float(pickup.latitude), float(pickup.longitude)),
                GeoPoint(float(dropoff.latitude), float(dropoff.longitude)),
            )
        )
        return RouteEstimate(distance_meters=max(0, meters), method=method)
    return RouteEstimate(
        distance_meters=0, method="posting_estimate:canonical_place_floor"
    )


@dataclass(frozen=True, slots=True)
class PostingPriceQuote:
    """The request's fixed price: the traveler's reward, Wassla's fee, the total."""

    traveler_reward_eur_cents: int
    economics: dict
    estimate: RouteEstimate
    commission_rate_bps: int
    pricing_version: str
    business_settings_version: int
    #: The sender's own weight story, so the app can say "Counts as 5 kg
    #: because of its size" without computing anything itself.
    actual_weight_kg: Decimal
    volumetric_weight_kg: Decimal
    chargeable_weight_kg: Decimal

    @property
    def sender_total_eur_cents(self) -> int:
        return int(self.economics["sender_total_minor"])

    def as_dict(self) -> dict:
        """The sender-facing contract. Every money value is EUR cents.

        `economics` carries `traveler_reward_minor`, `commission_rate_bps`,
        `platform_fee_minor` and `sender_total_minor`, so a client renders "you
        pay" and "they receive" without doing arithmetic of its own.

        The route estimate is reported as a method name only. The distance is
        derived from the sender's own endpoints, and publishing it would put a
        metre-accurate figure about a private address into a price payload.
        """

        return {
            "currency": "EUR",
            "traveler_reward_eur_cents": self.traveler_reward_eur_cents,
            "economics": dict(self.economics),
            "commission_rate_bps": self.commission_rate_bps,
            "pricing_version": self.pricing_version,
            "business_settings_version": self.business_settings_version,
            "actual_weight_kg": str(self.actual_weight_kg),
            "volumetric_weight_kg": str(self.volumetric_weight_kg),
            "chargeable_weight_kg": str(self.chargeable_weight_kg),
            "estimate_method": self.estimate.method,
            "estimate_basis": "route_free_straight_line",
        }


class _DraftRequest:
    """The pricing inputs of a request that may not exist yet.

    `calculate_pricing_quote` reads attributes, not rows, so a draft the sender
    is still filling in prices exactly as the saved request would. That is the
    point: the three numbers must be on screen *before* anything is written.
    """

    __slots__ = (
        "pickup_place",
        "delivery_place",
        "actual_weight_kg",
        "length_cm",
        "width_cm",
        "height_cm",
        "deadline_at",
        "ready_window_end",
    )

    def __init__(self, **fields):
        for name in self.__slots__:
            setattr(self, name, fields.get(name))


def draft_request(**fields) -> _DraftRequest:
    """Build the pricing inputs for a request the sender has not posted yet."""

    return _DraftRequest(**fields)


def fixed_reward_eur_cents(quote) -> int:
    """The traveler's fixed reward: the formula's suggested price for the estimate."""

    return quote.recommended_reward_eur_cents


def quote_posting_price(
    *,
    delivery_request,
    settings_version: BusinessSettingsVersion | None = None,
    at: datetime | None = None,
) -> PostingPriceQuote:
    """Price one request before any journey exists. Server-side only."""

    from apps.core.business_settings import get_active_business_settings

    settings_version = settings_version or get_active_business_settings()
    policy = Phase2Policy.from_settings(settings_version)
    estimate = estimate_request_route(delivery_request)
    arrival_estimate = (
        getattr(delivery_request, "ready_window_end", None) or at or timezone.now()
    )
    quote = calculate_pricing_quote(
        delivery_request=delivery_request,
        matched_distance_meters=estimate.distance_meters,
        matched_distance_method=estimate.method,
        added_distance_meters=0,
        estimated_arrival_at=arrival_estimate,
        policy=policy,
    )
    reward = fixed_reward_eur_cents(quote)
    return PostingPriceQuote(
        traveler_reward_eur_cents=reward,
        economics=calculate_offer_economics(reward, settings_version),
        estimate=estimate,
        commission_rate_bps=quote.commission_rate_bps,
        pricing_version=quote.pricing_version,
        business_settings_version=quote.business_settings_version,
        actual_weight_kg=quote.actual_weight_kg,
        volumetric_weight_kg=quote.volumetric_weight_kg,
        chargeable_weight_kg=quote.chargeable_weight_kg,
    )
