"""Which money figures each side of a delivery may read.

The owner's rule of 2026-12-25: the sender sees what they pay and what comes
back to them; the traveler sees what they are paid. Neither sees Wassla's fee,
nor any figure of the other side's that the fee could be worked out from. The
staff console and the stored rows keep the whole split.

Every payload that reaches a party and carries terms goes through `seen_by`,
so a frozen snapshot nested inside one is narrowed with it.
"""

from __future__ import annotations

SENDER = "sender"
TRAVELER = "traveler"

#: Wassla's own: the rate and what it earns.
_FEE_KEYS = frozenset(
    {
        "boost_commission_rate_bps",
        "boost_platform_fee_eur_cents",
        "boost_platform_fee_minor",
        "commission_dzd",
        "commission_rate_bps",
        "base_fee_dzd",
        "platform_fee_eur_cents",
        "platform_fee_minor",
        "platform_total_minor",
    }
)

#: What the sender pays and gets back.
_SENDER_KEYS = frozenset(
    {
        "boost_sender_cost_eur_cents",
        "card_amounts",
        "card_charge",
        "collected_eur_cents",
        "collected_total_eur_cents",
        "not_refunded_eur_cents",
        "sender_refund_eur_cents",
        "sender_total_minor",
        "sender_total_with_boost_minor",
        "total_dzd",
    }
)

#: What the traveler is paid, and the price parts their reward is made of.
_TRAVELER_KEYS = frozenset(
    {
        "base_amount_dzd",
        "boost_amount_minor",
        "boost_eur_cents",
        "boost_traveler_bonus_minor",
        "distance_band_base_cents",
        "global_floor_cents",
        "minimum_reward_eur_cents",
        "total_offered_reward_eur_cents",
        "traveler_compensation_eur_cents",
        "traveler_payout_eur_cents",
        "traveler_reward_eur_cents",
        "traveler_reward_minor",
        "traveler_seen_total_minor",
        "traveler_total_minor",
        "weight_component_cents",
    }
)

_HIDDEN = {
    SENDER: _FEE_KEYS | _TRAVELER_KEYS,
    TRAVELER: _FEE_KEYS | _SENDER_KEYS,
    None: _FEE_KEYS | _SENDER_KEYS | _TRAVELER_KEYS,
}


def side_of(viewer_id: int | None, *, sender_id: int, traveler_id: int) -> str | None:
    if viewer_id is None:
        return None
    if viewer_id == sender_id:
        return SENDER
    return TRAVELER if viewer_id == traveler_id else None


def seen_by(side: str | None, payload):
    """`payload` without the figures `side` may not read. No side reads none."""

    hidden = _HIDDEN[side]

    def narrow(value):
        if isinstance(value, dict):
            return {key: narrow(item) for key, item in value.items() if key not in hidden}
        if isinstance(value, (list, tuple)):
            return [narrow(item) for item in value]
        return value

    return narrow(payload)
