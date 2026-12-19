"""Parcel category catalogue reads: one ordered query decides what a
destination may select, for the public list and for posting's locked read.

A root without children is selectable itself; a root with children is only a
grouping unless its weight mode is envelope, which keeps it directly
selectable and listed even when every child is ineligible.
"""

from __future__ import annotations

from collections.abc import Iterable
from decimal import Decimal

from django.db.models import Q
from rest_framework import status
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.core.throttles import PUBLIC_READ_THROTTLES, MemberScopedRateThrottle
from apps.locations.models import Place

from .models import ParcelCategory

#: Keys that carry a warning before posting; every other key answers null.
WARNING_CODES = {"medicine": "medicine", "perfumes": "perfumes"}

MAX_PLACE_ID = 9_223_372_036_854_775_807


def category_labels(row: ParcelCategory) -> dict[str, str]:
    """The stored labels of one category, keyed by language."""
    return {"en": row.label_en, "fr": row.label_fr, "ar": row.label_ar}


def effective_weight(
    root: ParcelCategory, child: ParcelCategory | None = None
) -> tuple[str, Decimal | None]:
    """The resolved weight mode and default weight for a root or selected child.

    A child left at inherit takes its root's rule; a root left at inherit is
    weighed as an actual weight. The default only applies to envelope.
    """
    chosen = (
        child
        if child is not None
        and child.weight_mode != ParcelCategory.WeightMode.INHERIT
        else root
    )
    mode = chosen.weight_mode
    if mode == ParcelCategory.WeightMode.INHERIT:
        mode = ParcelCategory.WeightMode.ACTUAL
    if mode != ParcelCategory.WeightMode.ENVELOPE:
        return mode, None
    return mode, chosen.default_weight_kg


def effective_prompt(
    root: ParcelCategory, child: ParcelCategory | None = None
) -> dict[str, str] | None:
    """The proof prompt in force, or None when no proof is required.

    A child left at inherit takes its root's rule; a child explicitly off
    declines an inherited proof. A root left at inherit resolves to off.
    """
    chosen = (
        child
        if child is not None
        and child.proof_mode != ParcelCategory.ProofMode.INHERIT
        else root
    )
    if chosen.proof_mode != ParcelCategory.ProofMode.REQUIRED:
        return None
    return {
        "en": chosen.proof_prompt_en,
        "fr": chosen.proof_prompt_fr,
        "ar": chosen.proof_prompt_ar,
    }


def effective_approval(
    root: ParcelCategory, child: ParcelCategory | None = None
) -> bool:
    """Whether a root, or its selected child, needs staff approval.

    Required proof always needs approval; otherwise a child left unset (None)
    inherits its root and an explicit True or False overrides the root.
    """
    if effective_prompt(root, child) is not None:
        return True
    if child is not None and child.requires_approval is not None:
        return bool(child.requires_approval)
    return bool(root.requires_approval)


def _country(country_code: str | None) -> str | None:
    value = (country_code or "").strip().upper()
    return value or None


def _eligible(row: ParcelCategory, country: str | None) -> bool:
    return bool(row.active) and (
        country is None or country not in (row.blocked_destination_countries or ())
    )


def category_tree(
    *,
    country_code: str | None = None,
    lock: bool = False,
    root_keys: Iterable[str] | None = None,
) -> list[tuple[ParcelCategory, list[ParcelCategory]]]:
    """Selectable roots with their selectable children, in display order.

    One bulk read. A root disappears with its branch when it is inactive or
    blocked for the destination; a root with children left with none eligible
    is dropped rather than offered alone, unless its weight mode is envelope.
    `root_keys` narrows the read to the chosen roots and all their children,
    inactive ones included so a grouping root is still known to have children.
    `lock` takes `SELECT ... FOR UPDATE` on those rows only, so the caller
    must hold a transaction.
    """
    country = _country(country_code)
    query = ParcelCategory.objects.all()
    if root_keys is not None:
        chosen = ParcelCategory.objects.filter(
            parent_id__isnull=True, key__in=root_keys
        ).values("pk")
        query = query.filter(Q(parent_id__in=chosen) | Q(pk__in=chosen))
    if lock:
        query = query.select_for_update()
    rows = list(query.order_by("sort_order", "key"))
    children_by_parent: dict[int, list[ParcelCategory]] = {}
    for row in rows:
        if row.parent_id is not None:
            children_by_parent.setdefault(row.parent_id, []).append(row)
    tree = []
    for root in rows:
        if root.parent_id is not None or not _eligible(root, country):
            continue
        all_children = children_by_parent.get(root.pk, [])
        children = [row for row in all_children if _eligible(row, country)]
        root_mode, _ = effective_weight(root)
        if (
            all_children
            and not children
            and root_mode != ParcelCategory.WeightMode.ENVELOPE
        ):
            continue
        tree.append((root, children))
    return tree


def _public_node(
    row: ParcelCategory, children: list[dict], root: ParcelCategory
) -> dict:
    is_root = row is root
    mode, default_weight = effective_weight(root, None if is_root else row)
    return {
        "key": row.key,
        "labels": category_labels(row),
        "icon": row.icon or None,
        "sort_order": row.sort_order,
        "warning_code": WARNING_CODES.get(row.key),
        "requires_approval": effective_approval(root, None if is_root else row),
        "selectable": (
            not is_root
            or mode == ParcelCategory.WeightMode.ENVELOPE
            or not children
        ),
        "weight_mode": mode,
        "default_weight_kg": (
            f"{default_weight:.2f}" if default_weight is not None else None
        ),
        "proof_prompt": effective_prompt(root, None if is_root else row),
        "children": children,
    }


class ParcelCategoryListView(APIView):
    """`GET /api/parcels/categories[?delivery_place_id=]` — public read."""

    permission_classes = (AllowAny,)
    throttle_classes = (*PUBLIC_READ_THROTTLES, MemberScopedRateThrottle)
    throttle_scope = "matching_discovery"

    def get(self, request: Request) -> Response:
        raw_place_id = (request.query_params.get("delivery_place_id") or "").strip()
        country_code = None
        if raw_place_id:
            if (
                not raw_place_id.isascii()
                or not raw_place_id.isdecimal()
                or len(raw_place_id) > 19
                or int(raw_place_id) > MAX_PLACE_ID
            ):
                return _invalid_delivery_place()
            country_code = (
                Place.objects.filter(pk=int(raw_place_id), active=True)
                .values_list("country_id", flat=True)
                .first()
            )
            if country_code is None:
                return _invalid_delivery_place()
        categories = [
            _public_node(
                root,
                [_public_node(child, [], root) for child in children],
                root,
            )
            for root, children in category_tree(country_code=country_code)
        ]
        return Response({"categories": categories})


def _invalid_delivery_place() -> Response:
    return Response(
        {
            "code": "invalid_delivery_place",
            "detail": "delivery_place_id must name an active place.",
        },
        status=status.HTTP_400_BAD_REQUEST,
    )
