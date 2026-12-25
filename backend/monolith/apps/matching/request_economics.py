"""J6.3 — a request's Boost-inclusive economics, before any Offer exists.

## Why this exists

The request pricing quote published the base economics (`chosen_economics`:
reward, commission, base sender total) and, separately, the Boost block. Nothing
on it said what the sender actually owes once they add a Boost, so the posting
screen showed "Total sender cost €37.50" for a €30.00 reward with a €5.00 Boost
whose Deal will be €43.75. The client could not fix that without adding money
up itself.

## What this publishes

`chosen_terms`: what the sender would owe at the request's chosen reward and
current Boost under the active policy, under the same field names an Offer
(J6.1) and a Deal's `terms` already use:

* `sender_total_minor` -- before any Boost, same meaning as everywhere
* `sender_total_with_boost_minor` -- the Boost included
* `terms_status`

Only the sender reads this block, so it holds neither the traveler's pay nor
Wassla's fee (`apps.core.party_money`).

No arithmetic lives here. The base comes from `calculate_offer_economics` (what
an Offer freezes), the Boost from `resolve_committed_boost` (what acceptance
commits), the row from `build_terms` (what acceptance saves), and the total
from `DealTermsSnapshot`'s own property.

``provisional``
    A draft, or a request whose Boost the sender may still change. The figures
    are what committing right now would freeze; a later Admin revision or Boost
    edit may move them, exactly as it may move an open Offer.
``frozen``
    A committed request. Read from its Deal's immutable terms, never from the
    request columns, which funding clears.
``unavailable``
    No chosen reward yet, or a closed request with no Deal terms to report.
"""

from __future__ import annotations

from apps.deals.models import Deal, DealTermsSnapshot

from .offer_economics import (
    BOOST_TERMS_FROZEN,
    BOOST_TERMS_PROVISIONAL,
    BOOST_TERMS_UNAVAILABLE,
    build_terms,
)

REQUEST_TERMS_MONEY_FIELDS = ("sender_total_minor", "sender_total_with_boost_minor")

#: Deal states whose terms no longer describe anything the sender owes.
_DEAD_DEAL_STATUSES = (
    Deal.Status.CANCELLED,
    Deal.Status.EXPIRED,
    Deal.Status.PAYMENT_FAILED,
)


def request_terms_payload(terms: DealTermsSnapshot, *, status: str) -> dict:
    return {
        "terms_status": status,
        "currency": str(terms.currency),
        "sender_total_minor": int(terms.sender_total_minor),
        "sender_total_with_boost_minor": terms.sender_total_with_boost_minor,
    }


def unavailable_request_terms() -> dict:
    return {
        "terms_status": BOOST_TERMS_UNAVAILABLE,
        "currency": "EUR",
        **{field: None for field in REQUEST_TERMS_MONEY_FIELDS},
    }


def saved_request_terms(delivery_request, *, chosen_economics: dict | None) -> dict:
    """`chosen_terms` for a saved request, from the source that is authoritative.

    While the Boost is still the sender's to change, the figures are what
    acceptance would commit now, exactly as `_accept_offer_locked` resolves
    it. Once committed, the Deal's frozen
    terms are the only truth; the request's own Boost column is not.
    """

    from apps.boosts.services import PRE_COMMITMENT_STATUSES, resolve_committed_boost  # noqa: WPS433

    if delivery_request.status in PRE_COMMITMENT_STATUSES:
        if chosen_economics is None:
            return unavailable_request_terms()
        terms = build_terms(
            economics=chosen_economics, boost=resolve_committed_boost(delivery_request),
        )
        return request_terms_payload(terms, status=BOOST_TERMS_PROVISIONAL)

    deal = (
        Deal.objects.filter(delivery_request_id=delivery_request.pk)
        .exclude(status__in=_DEAD_DEAL_STATUSES)
        .select_related("terms")
        .order_by("-created_at", "-pk")
        .first()
    )
    try:
        terms = deal.terms if deal is not None else None
    except DealTermsSnapshot.DoesNotExist:
        terms = None
    if (
        terms is None
        or terms.is_legacy
        or terms.currency != DealTermsSnapshot.Currency.EUR
    ):
        return unavailable_request_terms()
    return request_terms_payload(terms, status=BOOST_TERMS_FROZEN)
