"""Product declarations for a parcel: shared by the draft quote and posting.

A sender describes the parcel as a bounded list of product lines. Each line
names an eligible catalogue root and, when that root groups children, one of
its eligible children, except an envelope root which stays directly selectable.
A line's weight rule comes from the catalogue: an envelope has no weight of its
own and takes its catalogue default or the marketplace weight step; an actual
line declares its total weight. The server sums the lines once, derives the
single summary category and freezes the labels the sender saw into the stored
snapshot.
"""

from __future__ import annotations

from collections.abc import Mapping
from dataclasses import dataclass
from decimal import Decimal

from rest_framework import serializers

from .catalogue import (
    category_labels,
    category_tree,
    effective_approval,
    effective_prompt,
    effective_weight,
)
from .models import ParcelCategory

DOCUMENTS = "documents"
ELECTRONICS = "electronics"
MAX_PRODUCTS = 20
MAX_LINE_QUANTITY = 999
MAX_TOTAL_WEIGHT_KG = Decimal("100.00")
MAX_TOTAL_VALUE_EUR_CENTS = 100_000_000
MAX_BIGINT_ID = 9_223_372_036_854_775_807


class ProductLineSerializer(serializers.Serializer):
    """One strict product line: line totals cover every unit of the line."""

    category = serializers.CharField(max_length=32)
    subcategory = serializers.CharField(max_length=32, required=False)
    description = serializers.CharField(
        max_length=2000,
        trim_whitespace=True,
        required=False,
        allow_blank=True,
    )
    quantity = serializers.IntegerField(
        min_value=1, max_value=MAX_LINE_QUANTITY, required=False
    )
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
    proof_id = serializers.IntegerField(
        min_value=1, max_value=MAX_BIGINT_ID, required=False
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
        attrs = super().to_internal_value(data)
        if not attrs.get("description"):
            attrs.pop("description", None)
        return attrs


class ProductsField(serializers.ListField):
    """The bounded product list the quote and create contracts share."""

    def __init__(self, **kwargs):
        kwargs.setdefault("child", ProductLineSerializer())
        kwargs.setdefault("min_length", 1)
        kwargs.setdefault("max_length", MAX_PRODUCTS)
        super().__init__(**kwargs)


@dataclass(frozen=True, slots=True)
class ProductFacts:
    category: str
    actual_weight_kg: Decimal | None
    envelope_default_weight_kg: Decimal | None
    has_envelope: bool
    value_eur_cents: int

    @property
    def weight_kg(self) -> Decimal:
        """The parcel's aggregate weight: actual lines plus the envelope's once.

        The marketplace step for an envelope without a catalogue default is
        resolved at use time, so a missing business-settings row surfaces in
        the pricing caller's existing error handling rather than validation.
        The total is capped here so that fallback step counts too.
        """
        weight = self.actual_weight_kg or Decimal("0.00")
        if self.has_envelope:
            if self.envelope_default_weight_kg is not None:
                weight += self.envelope_default_weight_kg
            else:
                from .services import effective_weight_kg

                weight += effective_weight_kg(category=DOCUMENTS, actual_weight_kg=None)
        if weight > MAX_TOTAL_WEIGHT_KG:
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
        return weight


@dataclass(frozen=True, slots=True)
class ProductDeclaration:
    snapshots: list[dict]
    facts: ProductFacts
    requires_approval: bool
    proof_prompts: list[dict | None]


def validate_product_facts(
    products: list[dict], attrs: dict, rules: list[tuple[str, Decimal | None]]
) -> ProductFacts:
    """The pricing and size rules shared by the draft quote and posting.

    `rules` is each line's catalogue weight rule resolved from the same
    catalogue rows as the declaration. An envelope has no line weight or
    description, at most one may be declared and its quantity is one. An
    envelope-only parcel has no dimensions; any actual lines need quantity and
    weight, and dimensions are mandatory when any line is electronics. An
    actual line outside documents also needs a declared value above zero. The
    marketplace step is not resolved here: the aggregate weight cap is enforced
    by `ProductFacts.weight_kg`.
    """

    envelope = [mode == ParcelCategory.WeightMode.ENVELOPE for mode, _ in rules]
    actual_indexes = [index for index, flag in enumerate(envelope) if not flag]
    envelope_only = not actual_indexes and bool(products)
    has_electronics = any(line["category"] == ELECTRONICS for line in products)
    errors: dict = {}
    line_errors = [{} for _ in products]
    envelope_seen = False

    for index, line in enumerate(products):
        if envelope[index]:
            if line.get("total_weight_kg") is not None:
                line_errors[index]["total_weight_kg"] = [
                    serializers.ErrorDetail(
                        "A documents request has no weight.",
                        code="documents_have_no_weight",
                    )
                ]
            quantity = line.get("quantity")
            if quantity is not None and quantity > 1:
                line_errors[index]["quantity"] = [
                    serializers.ErrorDetail(
                        "An envelope has a quantity of one.", code="max_value"
                    )
                ]
            if line.get("description"):
                line_errors[index]["description"] = [
                    serializers.ErrorDetail(
                        "An envelope has no description.",
                        code="documents_have_no_description",
                    )
                ]
            if envelope_seen:
                line_errors[index]["category"] = [
                    serializers.ErrorDetail(
                        "Only one envelope item may be declared.",
                        code="envelope_max_one",
                    )
                ]
            envelope_seen = True
            continue
        if line.get("quantity") is None:
            line_errors[index]["quantity"] = [
                serializers.ErrorDetail("This field is required.", code="required")
            ]
        if line.get("total_weight_kg") is None:
            line_errors[index]["total_weight_kg"] = [
                serializers.ErrorDetail("This field is required.", code="required")
            ]
        if line["category"] != DOCUMENTS and line["total_value_eur_cents"] < 1:
            line_errors[index]["total_value_eur_cents"] = [
                serializers.ErrorDetail(
                    "Enter a number greater than zero.", code="min_value"
                )
            ]

    if envelope_only:
        for field in ("length_cm", "width_cm", "height_cm"):
            if attrs.get(field) is not None:
                errors[field] = [
                    serializers.ErrorDetail(
                        "A documents request has no dimensions.",
                        code="documents_have_no_dimensions",
                    )
                ]
    else:
        present = [
            attrs.get(field)
            for field in ("length_cm", "width_cm", "height_cm")
            if attrs.get(field) is not None
        ]
        if has_electronics and not present:
            errors["dimensions"] = [
                serializers.ErrorDetail(
                    "An electronics item needs its size: length, width and height.",
                    code="dimensions_required",
                )
            ]
        elif present and len(present) != 3:
            # A partial set is not a volume: pricing and capacity read three
            # sides or none.
            errors["dimensions"] = [
                "Enter length, width and height together, or leave all three empty."
            ]
    if any(line_errors):
        errors["products"] = line_errors
    if errors:
        raise serializers.ValidationError(errors)

    actual_weight_kg = None
    if actual_indexes:
        actual_weight_kg = sum(
            (products[index]["total_weight_kg"] for index in actual_indexes),
            Decimal("0.00"),
        )
    has_envelope = envelope_seen
    envelope_default = (
        rules[next(index for index, flag in enumerate(envelope) if flag)][1]
        if has_envelope
        else None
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
        (products[index]["category"] for index in actual_indexes),
        products[0]["category"] if products else DOCUMENTS,
    )
    return ProductFacts(
        category=category,
        actual_weight_kg=actual_weight_kg,
        envelope_default_weight_kg=envelope_default,
        has_envelope=has_envelope,
        value_eur_cents=value_eur_cents,
    )


def declare_products(
    *,
    products: list[dict],
    attrs: dict,
    delivery_place,
    lock: bool = False,
) -> ProductDeclaration:
    """Validate a declaration against the destination catalogue and freeze it.

    A valid line whose root or selected child needs staff approval is kept and
    flags the whole declaration rather than being refused. One bulk catalogue
    read for the whole list decides eligibility, the effective weight rule,
    the approval flag and the proof prompt; no per-line queries. The `lock`
    read takes the chosen branches' catalogue rows for update, so posting
    checks the same rows it snapshots without serializing other branches.
    """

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
    resolved = []
    rules = []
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
        elif children and effective_weight(root)[0] != ParcelCategory.WeightMode.ENVELOPE:
            line_errors[index]["subcategory"] = [
                serializers.ErrorDetail(
                    "This field is required for this category.",
                    code="required",
                )
            ]
        if line_errors[index]:
            continue
        resolved.append((root, child))
        rules.append(effective_weight(root, child))
    # Refuse unknown categories before the facts fall back to a wrong rule.
    if any(line_errors):
        raise serializers.ValidationError({"products": line_errors})
    facts = validate_product_facts(products, attrs, rules)

    snapshots = []
    proof_prompts = []
    requires_approval = False
    for index, line in enumerate(products):
        root, child = resolved[index]
        mode, _ = rules[index]
        requires_approval = requires_approval or effective_approval(root, child)
        proof_prompts.append(effective_prompt(root, child))
        is_envelope = mode == ParcelCategory.WeightMode.ENVELOPE
        snapshot = {
            "category": root.key,
            "category_labels": category_labels(root),
            "subcategory": child.key if child is not None else None,
            "subcategory_labels": (
                category_labels(child) if child is not None else None
            ),
            "quantity": line.get("quantity", 1) if is_envelope else line["quantity"],
            "total_weight_kg": (
                str(line["total_weight_kg"].quantize(Decimal("0.01")))
                if not is_envelope and line.get("total_weight_kg") is not None
                else None
            ),
            "total_value_eur_cents": line["total_value_eur_cents"],
        }
        if line.get("description"):
            snapshot["description"] = line["description"]
        snapshots.append(snapshot)
    return ProductDeclaration(
        snapshots=snapshots,
        facts=facts,
        requires_approval=requires_approval,
        proof_prompts=proof_prompts,
    )
