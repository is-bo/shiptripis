"""The overview's "Start with …": the oldest row of the most urgent queue, by name.

It reads that one queue's rows (`worklist.rows`), so it can never point at something the
list below does not count. A staff member's own case is skipped: they may not decide it.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from datetime import datetime

from django.urls import reverse

from apps.parcels import tracking

from . import worklist
from .console_presenters import age_label
from .people_links import display_name


@dataclass(frozen=True, slots=True)
class _Start:
    #: What the row is, after "Start with ".
    name: Callable[[object], str]
    route: str
    related: tuple[str, ...]
    icon: str
    argument: Callable[[object], object] = lambda row: row.pk


_NAMES = {
    "id_checks": _Start(lambda r: f"{display_name(r.user)}’s ID", "kyc-detail", ("user",), "id"),
    "tickets": _Start(
        lambda r: f"{display_name(r.leg.journey.traveler)}’s ticket", "proof-detail",
        ("leg__journey__traveler",), "ticket",
    ),
    "disputes": _Start(
        lambda r: f"the dispute about {tracking.for_deal(r.deal)}", "dispute-detail",
        ("deal__delivery_request",), "scales",
    ),
    "problems": _Start(
        lambda r: f"the problem on {tracking.for_deal(r.deal)}", "problem-detail",
        ("deal__delivery_request",), "warn",
    ),
    "support": _Start(
        lambda r: f"{display_name(r.member)}’s message", "support-chat", ("member",), "chat",
        lambda r: r.member_id,
    ),
    "parcel_approvals": _Start(
        lambda r: f"the paid parcel {r.tracking_number}", "request-approval", (), "approve-box",
    ),
    "deletion_requests": _Start(
        lambda r: f"{display_name(r.user)}’s deletion request", "user-detail", ("user",),
        "person", lambda r: r.user_id,
    ),
    "payout_methods": _Start(
        lambda r: f"{display_name(r.traveler)}’s payout method", "payout-review-detail",
        ("traveler",), "bank", lambda r: r.public_reference,
    ),
    "payments": _Start(
        lambda r: f"a payment from {display_name(r.payer)}", "payment-detail", ("payer",), "card",
    ),
    "refunds": _Start(
        lambda r: f"the refund to {display_name(r.attempt.payer)}", "refund-detail",
        ("attempt__payer",), "refund",
    ),
    "payouts": _Start(
        lambda r: f"{display_name(r.traveler)}’s payout", "payout-detail", ("traveler",), "wallet",
    ),
    "unresolved_payouts": _Start(
        lambda r: f"{display_name(r.traveler)}’s payout", "payout-detail", ("traveler",), "wallet",
    ),
}


def first(admin, raised, now: datetime) -> dict | None:
    """The first raised queue whose rows have a name; ``None`` when none has."""

    for item in raised:
        start = _NAMES.get(item.code)
        if start is None:
            continue
        row = worklist.oldest_row(item.code, admin, start.related)
        if row is None:
            continue
        waited = f"Waiting for {age_label(row.waiting_since)}. " if row.waiting_since else ""
        return {
            "icon": start.icon,
            "title": f"Start with {start.name(row)}",
            "text": waited + item.hint,
            "url": reverse(f"admin_console:{start.route}", args=(start.argument(row),)),
        }
    return None
