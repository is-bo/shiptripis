from __future__ import annotations

from copy import copy
from dataclasses import dataclass
from datetime import datetime

from django.utils import timezone

from .compatibility import ADJUSTABLE_TIMING_CODES


def timing_rejection_codes(offer) -> tuple[str, ...]:
    snapshot = offer.terms_snapshot.get("compatibility") or {}
    return tuple(
        code
        for code in snapshot.get("rejection_codes", ())
        if code in ADJUSTABLE_TIMING_CODES
    )


@dataclass(frozen=True, slots=True)
class OfferTiming:
    """An explicit pickup and scheduled arrival proposed for one offer."""

    pickup_at: datetime
    delivery_at: datetime

    @classmethod
    def from_offer(cls, offer) -> OfferTiming | None:
        raw = offer.terms_snapshot.get("timing")
        if not isinstance(raw, dict):
            return None
        try:
            timing = cls(
                pickup_at=datetime.fromisoformat(raw["pickup_at"]),
                delivery_at=datetime.fromisoformat(raw["delivery_at"]),
            )
        except (KeyError, TypeError, ValueError):
            return None
        return timing if timing.is_chronological() else None

    def is_chronological(self) -> bool:
        return (
            timezone.is_aware(self.pickup_at)
            and timezone.is_aware(self.delivery_at)
            and self.pickup_at < self.delivery_at
        )

    def as_dict(self) -> dict[str, str]:
        return {
            "pickup_at": self.pickup_at.isoformat(),
            "delivery_at": self.delivery_at.isoformat(),
        }

    def apply_to_request(self, request):
        """Use the proposal's exact pickup and deadline in the shared gates."""

        timed_request = copy(request)
        timed_request.ready_window_start = self.pickup_at
        timed_request.ready_window_end = self.pickup_at
        timed_request.deadline_at = self.delivery_at
        return timed_request
