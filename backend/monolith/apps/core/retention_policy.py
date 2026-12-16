"""Days to keep personal evidence after the last related case closes."""

from __future__ import annotations

RETENTION_CLASSES = ("delivery_media", "chat", "payment_evidence", "contacts")
# Bound date arithmetic and reject accidental oversized values.
MIN_RETENTION_DAYS = 90
MAX_RETENTION_DAYS = 36_500


class InvalidRetentionPolicy(ValueError):
    code = "retention_policy_unavailable"


def parse_retention_days(policy: dict) -> dict[str, int]:
    """Only a revision without this section gets defaults. Never guess a missing period."""
    if not isinstance(policy, dict):
        raise InvalidRetentionPolicy("A business settings policy is required.")
    if "retention_days" not in policy:
        return dict.fromkeys(RETENTION_CLASSES, MIN_RETENTION_DAYS)
    days = policy["retention_days"]
    if not isinstance(days, dict) or days.keys() != set(RETENTION_CLASSES):
        raise InvalidRetentionPolicy("Supply exactly the four retention periods.")
    if any(
        type(value) is not int or not MIN_RETENTION_DAYS <= value <= MAX_RETENTION_DAYS
        for value in days.values()
    ):
        raise InvalidRetentionPolicy(
            f"Retention periods must be whole days from {MIN_RETENTION_DAYS} to {MAX_RETENTION_DAYS}."
        )
    return days.copy()


def retention_days() -> dict[str, int]:
    from .business_settings import get_active_business_settings

    return parse_retention_days(get_active_business_settings().policy)
