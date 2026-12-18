"""Product declarations for a parcel: shared by the draft quote and posting.

A sender describes the parcel as a bounded list of product lines. Each line
names an eligible catalogue root and, when that root groups children, one of
its eligible children. Line totals cover every unit of the line; the server
sums the lines once, derives the single summary category and freezes the
labels the sender saw into the stored snapshot.
"""

from __future__ import annotations

from collections.abc import Mapping
from dataclasses import dataclass
from decimal import Decimal

from rest_framework import serializers

from .catalogue import category_labels, category_tree

DOCUMENTS = "documents"
ELECTRONICS = "electronics"
MAX_PRODUCTS = 20
MAX_LINE_QUANTITY = 2_147_483_647
MAX_TOTAL_WEIGHT_KG = Decimal("100.00")
MAX_TOTAL_VALUE_EUR_CENTS = 100_000_000


class ProductLineSerializer(serializers.Serializer):
    """One strict product line: line totals cover every unit of the line."""

    category = serializers.CharField(max_length=32)
    subcategory = serializers.CharField(max_length=32, required=False)
    quantity = serializers.IntegerField(min_value=1, max_value=MAX_LINE_QUANTITY)
    total_weight_kg = serializers.DecimalField(
        max_digits=6,
        decimal_places=2,
        min_value=Decimal("0.01"),
        max_value=MAX_TOTAL_WEIGHT_KG,
        required=False,
        allow_null=True,
    )
    total_value_eur_cents = serializers.IntegerField(
        min_value=0,
        max_value=MAX_TOTAL_VALUE_EUR_CENTS,
    )

    def to_internal_value(self, data):
        if isinstance(data, Mapping):
            unexpected = sorted(set(data) - set(self.fields))
            if unexpected:
                raise serializers.ValidationError(
                    {
                        field: "This field is not accepted in a product line."
                        for field in unexpected
                    }
                )
        return super().to_internal_value(data)


class ProductsField(serializers.ListField):
    """The bounded product list the quote and create contracts share."""

    def __init__(self, **kwargs):
        kwargs.setdefault("child", ProductLineSerializer())
        kwargs.setdefault("min_length", 1)
        kwargs.setdefault("max_length", MAX_PRODUCTS)
        super().__init__(**kwargs)


@dataclass(frozen=True, slots=True)
class ProductFacts:
    documents_only: bool
    category: str
    raw_weight_kg: Decimal | None
    value_eur_cents: int

    @property
    def weight_kg(self) -> Decimal:
        """The aggregate weight, or the policy's single weight step for documents.

        Resolved at use time, so a missing business-settings row surfaces in
        the pricing caller's existing error handling rather than validation.
        """
        if self.raw_weight_kg is not None:
            return self.raw_weight_kg
        from .services import effective_weight_kg

        return effective_weight_kg(category=DOCUMENTS, actual_weight_kg=None)


@dataclass(frozen=True, slots=True)
class ProductDeclaration:
    snapshots: list[dict]
    facts: ProductFacts


def validate_product_facts(products: list[dict], attrs: dict) -> ProductFacts:
    """The pricing and size rules shared by the draft quote and posting.

    A documents-only parcel has no line weight and no dimensions; it keeps the
    marketplace's weight step once. Any other parcel needs every line's weight,
    documents included, and dimensions are mandatory when any line is
    electronics.
    """

    documents_only = all(line["category"] == DOCUMENTS for line in products)
    has_electronics = any(line["category"] == ELECTRONICS for line in products)
    errors: dict = {}
    line_errors = [{} for _ in products]

    if documents_only:
        for index, line in enumerate(products):
            if line.get("total_weight_kg") is not None:
                line_errors[index]["total_weight_kg"] = [
                    serializers.ErrorDetail(
                        "A documents request has no weight.",
                        code="documents_have_no_weight",
                    )
                ]
        for field in ("length_cm", "width_cm", "height_cm"):
            if attrs.get(field) is not None:
                errors[field] = serializers.ErrorDetail(
                    "A documents request has no dimensions.",
                    code="documents_have_no_dimensions",
                )
    else:
        for index, line in enumerate(products):
            if line.get("total_weight_kg") is None:
                line_errors[index]["total_weight_kg"] = [
                    serializers.ErrorDetail(
                        "This field is required.", code="required"
                    )
                ]
        present = [
            attrs.get(field)
            for field in ("length_cm", "width_cm", "height_cm")
            if attrs.get(field) is not None
        ]
        if has_electronics and not present:
            errors["dimensions"] = serializers.ErrorDetail(
                "An electronics item needs its size: length, width and height.",
                code="dimensions_required",
            )
        elif present and len(present) != 3:
            # A partial set is not a volume: pricing and capacity read three
            # sides or none.
            errors["dimensions"] = (
                "Enter length, width and height together, or leave all three empty."
            )
    if any(line_errors):
        errors["products"] = line_errors
    if errors:
        raise serializers.ValidationError(errors)

    raw_weight_kg = None
    if not documents_only:
        raw_weight_kg = sum(
            (line["total_weight_kg"] for line in products), Decimal("0.00")
        )
        if raw_weight_kg > MAX_TOTAL_WEIGHT_KG:
            raise serializers.ValidationError(
                {
                    "products": [
                        serializers.ErrorDetail(
                            "Total weight must not exceed 100 kg.",
                            code="max_value",
                        )
                    ]
                }
            )
    value_eur_cents = sum(line["total_value_eur_cents"] for line in products)
    if value_eur_cents > MAX_TOTAL_VALUE_EUR_CENTS:
        raise serializers.ValidationError(
            {
                "products": [
                    serializers.ErrorDetail(
                        "Total declared value must not exceed 1,000,000 EUR.",
                        code="max_value",
                    )
                ]
            }
        )
    category = next(
        (line["category"] for line in products if line["category"] != DOCUMENTS),
        DOCUMENTS,
    )
    return ProductFacts(
        documents_only=documents_only,
        category=category,
        raw_weight_kg=raw_weight_kg,
        value_eur_cents=value_eur_cents,
    )


def declare_products(
    *,
    products: list[dict],
    attrs: dict,
    delivery_place,
    lock: bool = False,
    facts: ProductFacts | None = None,
) -> ProductDeclaration:
    """Validate a declaration against the destination catalogue and freeze it.

    One bulk catalogue read for the whole list; no per-line queries. The
    `lock` read takes the chosen branches' catalogue rows for update, so
    posting checks the same rows it snapshots without serializing other
    branches. When the caller already validated the facts, pass them to avoid
    summing the lines again.
    """

    if facts is None:
        facts = validate_product_facts(products, attrs)
    tree = category_tree(
        country_code=delivery_place.country_id,
        lock=lock,
        root_keys={line["category"] for line in products},
    )
    roots = {
        root.key: (root, {child.key: child for child in children})
        for root, children in tree
    }
    line_errors = [{} for _ in products]
    snapshots = []
    for index, line in enumerate(products):
        root_entry = roots.get(line["category"])
        if root_entry is None:
            line_errors[index]["category"] = [
                serializers.ErrorDetail(
                    "Choose an available category for this destination.",
                    code="invalid_category",
                )
            ]
            continue
        root, children = root_entry
        if root.requires_approval:
            line_errors[index]["category"] = [
                serializers.ErrorDetail(
                    "This category needs approval before it can be posted.",
                    code="requires_approval",
                )
            ]
        child = None
        if "subcategory" in line:
            child = children.get(line["subcategory"])
            if child is None:
                line_errors[index]["subcategory"] = [
                    serializers.ErrorDetail(
                        "Choose an available subcategory for this category.",
                        code="invalid_subcategory",
                    )
                ]
        elif children:
            line_errors[index]["subcategory"] = [
                serializers.ErrorDetail(
                    "This field is required for this category.",
                    code="required",
                )
            ]
        if child is not None and child.requires_approval:
            line_errors[index]["subcategory"] = [
                serializers.ErrorDetail(
                    "This subcategory needs approval before it can be posted.",
                    code="requires_approval",
                )
            ]
        if line_errors[index]:
            continue
        snapshots.append(
            {
                "category": root.key,
                "category_labels": category_labels(root),
                "subcategory": child.key if child is not None else None,
                "subcategory_labels": (
                    category_labels(child) if child is not None else None
                ),
                "quantity": line["quantity"],
                "total_weight_kg": (
                    str(line["total_weight_kg"].quantize(Decimal("0.01")))
                    if line.get("total_weight_kg") is not None
                    else None
                ),
                "total_value_eur_cents": line["total_value_eur_cents"],
            }
        )
    if any(line_errors):
        raise serializers.ValidationError({"products": line_errors})
    return ProductDeclaration(snapshots=snapshots, facts=facts)
