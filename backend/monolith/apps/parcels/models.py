"""Parcels schema.

Per ARCHITECTURE.md §11:
- `ParcelCategory` — the admin-editable category catalogue (one level deep).
- `ParcelRequest` — base row via Django multi-table inheritance.
- `DeliveryRequest(ParcelRequest)` — sender ships an item they already own.
- `ParcelMedia` — photos referencing object storage (bucket + object_key).

Status machine:
    awaiting_deposit → open → matched → in_transit → delivered → completed
                            ↘ cancelled
                            ↘ expired

The reward is fixed by the server at posting and paid, with Wassla's fee, before
the request opens (FP); `awaiting_deposit` is that full posting payment.
"""

from __future__ import annotations

import re
from copy import deepcopy
from decimal import Decimal

from django.conf import settings
from django.core.exceptions import ValidationError
from django.core.validators import MaxValueValidator, MinValueValidator, RegexValidator
from django.db import models
from django.utils import timezone

from . import tracking


category_key_validator = RegexValidator(
    regex=r"^[a-z0-9_]+$",
    message="Use lowercase letters, digits and underscores only.",
)


class ParcelCategory(models.Model):
    """An admin-editable category option, globally keyed and one level deep.

    The key is the stable identifier the parcel rows and product snapshots
    carry. A root without children is selectable itself; a root with children
    is only a grouping. `apps.parcels.catalogue` decides what a destination
    may select.
    """

    key = models.CharField(
        max_length=32,
        unique=True,
        validators=[category_key_validator],
    )
    parent = models.ForeignKey(
        "self",
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="children",
    )
    active = models.BooleanField(default=True)
    label_en = models.CharField(max_length=120)
    label_fr = models.CharField(max_length=120)
    label_ar = models.CharField(max_length=120)
    icon = models.CharField(max_length=64, blank=True, default="")
    sort_order = models.IntegerField(default=0)
    #: Uppercase ISO 3166-1 alpha-2 codes this category may not be delivered to.
    blocked_destination_countries = models.JSONField(default=list, blank=True)
    #: None on a child inherits its root; roots normalise None to False in `clean`.
    requires_approval = models.BooleanField(null=True, blank=True, default=None)

    class WeightMode(models.TextChoices):
        #: A child inherits its root; a root resolves inherit to actual.
        INHERIT = "inherit", "Inherit"
        ACTUAL = "actual", "Actual weight"
        ENVELOPE = "envelope", "Envelope"

    class ProofMode(models.TextChoices):
        #: A child inherits its root; a root resolves inherit to off.
        INHERIT = "inherit", "Inherit"
        OFF = "off", "Off"
        REQUIRED = "required", "Required"

    weight_mode = models.CharField(
        max_length=16,
        choices=WeightMode.choices,
        default=WeightMode.INHERIT,
    )
    #: Only allowed on a row whose own weight_mode is envelope.
    default_weight_kg = models.DecimalField(
        max_digits=5,
        decimal_places=2,
        null=True,
        blank=True,
        validators=[
            MinValueValidator(Decimal("0.01")),
            MaxValueValidator(Decimal("100.00")),
        ],
    )
    proof_mode = models.CharField(
        max_length=16,
        choices=ProofMode.choices,
        default=ProofMode.INHERIT,
    )
    proof_prompt_en = models.CharField(max_length=240, blank=True, default="")
    proof_prompt_fr = models.CharField(max_length=240, blank=True, default="")
    proof_prompt_ar = models.CharField(max_length=240, blank=True, default="")

    class Meta:
        db_table = "parcels_category"
        ordering = ["sort_order", "key"]
        constraints = [
            models.CheckConstraint(
                condition=models.Q(key__regex=r"^[a-z0-9_]+$"),
                name="parcels_category_key_format",
            ),
            models.CheckConstraint(
                condition=models.Q(parent__isnull=True)
                | ~models.Q(parent=models.F("id")),
                name="parcels_category_parent_not_self",
            ),
        ]

    def __str__(self) -> str:
        return self.key

    def clean(self):
        super().clean()
        if self.parent_id is None and self.requires_approval is None:
            self.requires_approval = False
        errors = {}
        stored = None
        if self.pk is not None:
            stored = (
                ParcelCategory.objects.filter(pk=self.pk)
                .values("key", "parent_id")
                .first()
            )
        if stored is not None:
            if self.key != stored["key"]:
                errors["key"] = "A category key cannot change after creation."
            if self.parent_id != stored["parent_id"]:
                errors["parent"] = "A category's parent cannot change after creation."
        for field in ("label_en", "label_fr", "label_ar"):
            if not str(getattr(self, field, "") or "").strip():
                errors[field] = "This label is required."
        blocked = self.blocked_destination_countries
        if not isinstance(blocked, list):
            errors["blocked_destination_countries"] = (
                "Blocked destination countries must be a list of ISO codes."
            )
        else:
            seen = set()
            for code in blocked:
                if not isinstance(code, str) or not re.fullmatch(r"[A-Z]{2}", code):
                    errors["blocked_destination_countries"] = (
                        "Use uppercase ISO 3166-1 alpha-2 country codes."
                    )
                    break
                if code in seen:
                    errors["blocked_destination_countries"] = (
                        "List each blocked destination country once."
                    )
                    break
                seen.add(code)
        if self.parent_id is not None:
            if self.pk is not None and self.parent_id == self.pk:
                errors.setdefault("parent", "A category cannot be its own parent.")
            else:
                parent_of_parent = (
                    ParcelCategory.objects.filter(pk=self.parent_id)
                    .values_list("parent_id", flat=True)
                    .first()
                )
                if parent_of_parent is not None:
                    errors.setdefault(
                        "parent", "A parent must itself be a top-level category."
                    )
                elif (
                    self.pk is not None
                    and ParcelCategory.objects.filter(parent_id=self.pk).exists()
                ):
                    errors.setdefault(
                        "parent", "A category with children cannot have a parent."
                    )
        prompts = {}
        for lang in ("en", "fr", "ar"):
            field = f"proof_prompt_{lang}"
            prompts[field] = str(getattr(self, field, "") or "").strip()
            setattr(self, field, prompts[field])
        if self.proof_mode == self.ProofMode.REQUIRED:
            for field, value in prompts.items():
                if not value:
                    errors[field] = "A proof prompt is required in all three languages."
        else:
            for field, value in prompts.items():
                if value:
                    errors[field] = (
                        "A proof prompt is only allowed when proof is required."
                    )
        if (
            self.default_weight_kg is not None
            and self.weight_mode != self.WeightMode.ENVELOPE
        ):
            errors["default_weight_kg"] = (
                "A default weight is only allowed with the envelope weight mode."
            )
        if errors:
            raise ValidationError(errors)

    def save(self, *args, **kwargs):
        self.full_clean()
        return super().save(*args, **kwargs)


class ParcelRequest(models.Model):
    """Base row for a sender's request; `DeliveryRequest` extends it."""

    class Kind(models.TextChoices):
        DELIVERY = "delivery", "Delivery"

    class Status(models.TextChoices):
        #: The sender has created the request but its full posting payment
        #: (the fixed price, FP) has not been captured, so it is not published,
        #: not discoverable and not proposable. Publication is the effect of a
        #: reconciled payment, never a client assertion.
        AWAITING_DEPOSIT = "awaiting_deposit", "Awaiting posting payment"
        #: The full posting payment is paid, but a category or subcategory on
        #: the declaration needs staff approval before the request is published.
        PENDING_APPROVAL = "pending_approval", "Awaiting approval"
        OPEN = "open", "Open"
        MATCHED = "matched", "Matched"
        IN_TRANSIT = "in_transit", "In transit"
        DELIVERED = "delivered", "Delivered"
        COMPLETED = "completed", "Completed"
        CANCELLED = "cancelled", "Cancelled"
        EXPIRED = "expired", "Expired"
        REJECTED = "rejected", "Rejected"

    #: Constants kept for modules that still read them (journeys' refused
    #: categories, the size rules). Parcel categories are dynamic keys from
    #: `ParcelCategory`, so neither field below carries these choices anymore.
    class ItemType(models.TextChoices):
        DOCUMENTS = "documents", "Documents"
        SMALL_BOX = "small_box", "Box"
        ELECTRONICS = "electronics", "Electronics"
        CLOTHING = "clothing", "Clothing"
        OTHER = "other", "Other"

    sender = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="parcel_requests",
    )
    client_operation_key = models.CharField(max_length=64, blank=True, default="", editable=False)
    client_operation_hash = models.CharField(max_length=64, blank=True, default="", editable=False)
    # A retry returns the accepted quote even if pricing policy has changed.
    client_operation_pricing = models.JSONField(null=True, editable=False)
    kind = models.CharField(max_length=12, choices=Kind.choices, db_index=True)

    item_type = models.CharField(max_length=32, default=ItemType.OTHER)
    description = models.TextField(blank=True, default="", max_length=2000)

    deadline_at = models.DateTimeField(
        null=True,
        blank=True,
        help_text="Latest acceptable delivery time. Used by matching.",
    )

    # When set, the sender aimed this request at one specific traveler, and
    # only that traveler's journeys are compatible with it (see
    # `apps.matching.compatibility` and `apps.matching.v1_services`).
    target_traveler = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name="targeted_parcels",
    )

    status = models.CharField(
        max_length=16, choices=Status.choices, default=Status.OPEN, db_index=True
    )
    #: Frozen at posting from the product declaration: any valid line's chosen
    #: category or subcategory needs staff approval before publication.
    # The database default keeps the previous release able to insert after a rollback.
    requires_approval = models.BooleanField(
        default=False, db_default=False, editable=False
    )

    #: The parcel's number for its whole life (spec 16). Drawn when the row is
    #: created, never changed and never reused. Read it through
    #: `apps.parcels.tracking.for_request` or `for_deal`.
    tracking_number = models.CharField(
        max_length=tracking.MAX_LENGTH,
        unique=True,
        editable=False,
        default=tracking.generate,
    )

    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        db_table = "parcels_request"
        constraints = [
            models.UniqueConstraint(
                fields=["sender", "client_operation_key"],
                condition=~models.Q(client_operation_key=""),
                name="parcel_unique_client_operation",
            ),
        ]
        ordering = ["-created_at"]
        indexes = [
            models.Index(fields=["sender", "-created_at"], name="parcels_sender_idx"),
            models.Index(fields=["kind", "status"], name="parcels_kind_status_idx"),
        ]

    def __str__(self) -> str:
        return f"#{self.id} {self.kind}"

    @classmethod
    def from_db(cls, db, field_names, values):
        instance = super().from_db(db, field_names, values)
        instance._stored_tracking_number = instance.__dict__.get("tracking_number")
        instance._stored_requires_approval = instance.__dict__.get(
            "requires_approval"
        )
        return instance

    def validate_unique(self, exclude=None):
        # The unique index is the authority on a new number, and the first save
        # draws another one on a collision; a read-then-insert check here would
        # only turn that retry into a validation error.
        super().validate_unique(exclude={*(exclude or ()), "tracking_number"})

    def save(self, *args, **kwargs):
        if not self._state.adding:
            self._refuse_tracking_number_change()
            self._refuse_requires_approval_change()
            return super().save(*args, **kwargs)
        if not tracking.is_valid(self.tracking_number):
            raise ValidationError(
                {"tracking_number": "This is not a Wassla tracking number."}
            )
        tracking.insert_with_new_number(
            self, lambda: super(ParcelRequest, self).save(*args, **kwargs)
        )
        self._stored_tracking_number = self.tracking_number
        self._stored_requires_approval = self.requires_approval

    def _refuse_requires_approval_change(self) -> None:
        if "requires_approval" not in self.__dict__:
            # Deferred and never assigned: nothing can have changed.
            return
        stored = getattr(self, "_stored_requires_approval", None)
        if stored is None:
            stored = (
                ParcelRequest.objects.filter(pk=self.pk)
                .values_list("requires_approval", flat=True)
                .first()
            )
        if stored and not self.requires_approval:
            raise ValidationError(
                {
                    "requires_approval": (
                        "A parcel's approval requirement cannot change after posting."
                    )
                }
            )

    def _refuse_tracking_number_change(self) -> None:
        if "tracking_number" not in self.__dict__:
            # Deferred and never assigned: nothing can have changed.
            return
        stored = getattr(self, "_stored_tracking_number", None)
        if stored is None:
            stored = (
                ParcelRequest.objects.filter(pk=self.pk)
                .values_list("tracking_number", flat=True)
                .first()
            )
        if stored is not None and stored != self.tracking_number:
            raise ValidationError(
                {"tracking_number": "A parcel's tracking number never changes."}
            )


class DeliveryRequest(ParcelRequest):
    """Sender already owns the item; offers a base amount, traveler keeps 75%.

    The route is two catalogue places. The optional Location rows are
    operational preferred pickup/dropoff details; they are scoped to the
    selected Place and never participate in matching.
    """

    pickup_place = models.ForeignKey(
        "locations.Place",
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="delivery_requests_pickup",
    )
    delivery_place = models.ForeignKey(
        "locations.Place",
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="delivery_requests_delivery",
    )
    pickup_location = models.ForeignKey(
        "locations.Location",
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="delivery_requests_from",
    )
    delivery_location = models.ForeignKey(
        "locations.Location",
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="delivery_requests_to",
    )
    ready_window_start = models.DateTimeField(null=True, blank=True)
    ready_window_end = models.DateTimeField(null=True, blank=True)
    actual_weight_kg = models.DecimalField(
        max_digits=6,
        decimal_places=2,
        null=True,
        blank=True,
        validators=[
            MinValueValidator(Decimal("0.01")),
            MaxValueValidator(Decimal("100.00")),
        ],
    )
    length_cm = models.DecimalField(
        max_digits=6,
        decimal_places=2,
        null=True,
        blank=True,
        validators=[
            MinValueValidator(Decimal("0.01")),
            MaxValueValidator(Decimal("500.00")),
        ],
    )
    width_cm = models.DecimalField(
        max_digits=6,
        decimal_places=2,
        null=True,
        blank=True,
        validators=[
            MinValueValidator(Decimal("0.01")),
            MaxValueValidator(Decimal("500.00")),
        ],
    )
    height_cm = models.DecimalField(
        max_digits=6,
        decimal_places=2,
        null=True,
        blank=True,
        validators=[
            MinValueValidator(Decimal("0.01")),
            MaxValueValidator(Decimal("500.00")),
        ],
    )
    declared_value_eur_cents = models.PositiveBigIntegerField(null=True, blank=True)
    #: The fixed reward the traveler receives (FP), set by the server at
    #: posting from the price formula and paid by the sender with Wassla's fee
    #: before the request is published. Every offer carries exactly this
    #: reward (`apps.finance.services.posting_payment_economics`).
    traveler_reward_eur_cents = models.PositiveBigIntegerField(
        null=True,
        blank=True,
        validators=[MinValueValidator(1)],
        help_text=(
            "Fixed traveler reward in canonical EUR cents, set by the server at "
            "posting and paid with Wassla's fee before publication."
        ),
    )
    title = models.CharField(max_length=160, blank=True, default="")
    category = models.CharField(max_length=32, blank=True, default="")
    #: Immutable declaration snapshots (one JSON object per product), locked
    #: at posting from the catalogue option through `apps.parcels.catalogue`.
    # The database default keeps the previous release able to insert after a rollback.
    products = models.JSONField(default=list, db_default=[], blank=True)
    handling_notes = models.TextField(blank=True, default="", max_length=2000)
    fragile = models.BooleanField(default=False)
    #: Confirmed extra reward in canonical EUR cents. Funding transfers
    #: authority to the immutable Deal terms and clears the request amount.
    boost_eur_cents = models.PositiveBigIntegerField(default=0)
    # Ranking derives only from paid reward and the request deadline.
    ranking_boost_weight = models.PositiveSmallIntegerField(default=0)
    ranking_boost_expires_at = models.DateTimeField(null=True, blank=True)
    description_is_accurate = models.BooleanField(default=False)
    item_is_legal = models.BooleanField(default=False)
    no_prohibited_goods = models.BooleanField(default=False)
    declared_value_is_accurate = models.BooleanField(default=False)
    customs_responsibilities_understood = models.BooleanField(default=False)
    #: "Tell me if someone fits": a published trip that really fits this request
    #: notifies its sender (`apps.discovery.trip_fit`). On until they say no.
    # The database default keeps the previous release able to insert after a rollback.
    traveler_alerts = models.BooleanField(default=True, db_default=True)
    traveler_alerted_at = models.DateTimeField(null=True, blank=True)
    #: Staff hid the request from discovery; its status, deposit and payments
    #: are untouched (A2, `apps.parcels.moderation`).
    hidden_at = models.DateTimeField(null=True, blank=True)
    hidden_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="+",
    )
    hidden_reason = models.CharField(max_length=500, blank=True, default="")

    class Meta:
        db_table = "parcels_delivery"
        indexes = [
            models.Index(
                fields=["pickup_place", "delivery_place"],
                name="parcels_v1_place_route_idx",
            ),
            models.Index(
                fields=["ready_window_start", "ready_window_end"],
                name="parcels_v1_ready_window_idx",
            ),
            models.Index(
                fields=["ranking_boost_expires_at"],
                name="parcels_boost_expiry_idx",
            ),
        ]
        constraints = [
            models.CheckConstraint(
                condition=(
                    models.Q(pickup_place__isnull=False)
                    & models.Q(delivery_place__isnull=False)
                    & models.Q(ready_window_start__isnull=False)
                    & models.Q(ready_window_end__isnull=False)
                    & models.Q(actual_weight_kg__isnull=False)
                    & models.Q(declared_value_eur_cents__isnull=False)
                    & models.Q(traveler_reward_eur_cents__isnull=False)
                ),
                name="parcels_delivery_v1_required",
            ),
            models.CheckConstraint(
                condition=(
                    models.Q(pickup_location__isnull=True)
                    | models.Q(delivery_location__isnull=True)
                    | ~models.Q(pickup_location=models.F("delivery_location"))
                ),
                name="parcels_delivery_locations_differ",
            ),
            models.CheckConstraint(
                condition=(
                    models.Q(ready_window_start__isnull=True)
                    & models.Q(ready_window_end__isnull=True)
                )
                | (
                    models.Q(ready_window_start__isnull=False)
                    & models.Q(ready_window_end__isnull=False)
                    & models.Q(ready_window_start__lt=models.F("ready_window_end"))
                ),
                name="parcels_delivery_ready_window",
            ),
            models.CheckConstraint(
                condition=(
                    models.Q(actual_weight_kg__isnull=True)
                    | (
                        models.Q(actual_weight_kg__gt=0)
                        & models.Q(actual_weight_kg__lte=100)
                    )
                ),
                name="parcels_delivery_weight_range",
            ),
            models.CheckConstraint(
                condition=(
                    models.Q(length_cm__isnull=True)
                    & models.Q(width_cm__isnull=True)
                    & models.Q(height_cm__isnull=True)
                )
                | (
                    models.Q(length_cm__gt=0, length_cm__lte=500)
                    & models.Q(width_cm__gt=0, width_cm__lte=500)
                    & models.Q(height_cm__gt=0, height_cm__lte=500)
                ),
                name="parcels_delivery_dimensions",
            ),
            models.CheckConstraint(
                condition=(
                    models.Q(description_is_accurate=True)
                    & models.Q(item_is_legal=True)
                    & models.Q(no_prohibited_goods=True)
                    & models.Q(declared_value_is_accurate=True)
                    & models.Q(customs_responsibilities_understood=True)
                ),
                name="parcels_delivery_v1_safety",
            ),
            models.CheckConstraint(
                condition=(
                    models.Q(
                        ranking_boost_weight=0,
                        ranking_boost_expires_at__isnull=True,
                    )
                    | models.Q(
                        ranking_boost_weight__gt=0,
                        ranking_boost_expires_at__isnull=False,
                    )
                ),
                name="parcels_ranking_boost_pair",
            ),
        ]

    def clean(self):
        super().clean()
        errors = {}
        for field in ("pickup_place", "delivery_place"):
            place = getattr(self, field, None)
            if place is None:
                errors[field] = "A canonical locality or airport is required."
            elif not place.active or place.place_type not in {
                "locality",
                "airport",
            }:
                errors[field] = "Place must be an active selectable locality or airport."
        if self.pickup_place_id == self.delivery_place_id and self.pickup_place_id:
            errors["delivery_place"] = "Pickup and delivery places must differ."
        for field, place_field in (
            ("pickup_location", "pickup_place"),
            ("delivery_location", "delivery_place"),
        ):
            location = getattr(self, field, None)
            place = getattr(self, place_field, None)
            if location is not None and location.canonical_place_id != getattr(
                place, "pk", None
            ):
                errors[field] = (
                    "Preferred point must belong to its selected canonical place."
                )
        # The description is optional for every category (owner decision,
        # 2026-12-02); the title is the "What's inside?" line.
        required_fields = ["deadline_at", "title", "category"]
        for field in required_fields:
            if not getattr(self, field):
                errors[field] = "This field is required for V1 delivery requests."
        # Whether a category must state its size is a posting rule and lives
        # in the serializer helper; the model keeps only coherence. The
        # pricing and capacity story reads all three or none, and the
        # `parcels_delivery_dimensions` check constraint says the same in the
        # database, so a partial set is refused here with one message rather
        # than three identical ones.
        dimensions = [
            getattr(self, field) for field in ("length_cm", "width_cm", "height_cm")
        ]
        if any(value is not None for value in dimensions) and any(
            value is None for value in dimensions
        ):
            errors["dimensions"] = (
                "Length, width and height must be supplied together, or all left empty."
            )
        if (
            self.ready_window_end is not None
            and self.deadline_at is not None
            and self.ready_window_end > self.deadline_at
        ):
            errors["deadline_at"] = "Deadline must not precede the ready-window end."
        if not isinstance(self.products, list):
            errors["products"] = "Products must be a list of declaration snapshots."
        elif any(not isinstance(item, dict) for item in self.products):
            errors["products"] = "Each product snapshot must be a JSON object."
        if errors:
            raise ValidationError(errors)

    @classmethod
    def from_db(cls, db, field_names, values):
        instance = super().from_db(db, field_names, values)
        if "products" in instance.__dict__:
            instance._stored_products = deepcopy(instance.products)
        return instance

    def _refuse_products_change(self) -> None:
        if "products" not in self.__dict__:
            # Deferred and never assigned: nothing can have changed.
            return
        stored = getattr(self, "_stored_products", None)
        if stored is None:
            stored = (
                DeliveryRequest.objects.filter(pk=self.pk)
                .values_list("products", flat=True)
                .first()
            )
        if stored is not None and stored != self.products:
            raise ValidationError(
                {"products": "Product declarations cannot change after posting."}
            )

    def save(self, *args, **kwargs):
        if not self._state.adding:
            self._refuse_products_change()
        self.full_clean()
        result = super().save(*args, **kwargs)
        self._stored_products = deepcopy(self.products)
        return result

    def get_category_display(self) -> str:
        """The English label frozen in the product snapshot; never a query."""
        for item in self.products or ():
            if (
                isinstance(item, dict)
                and item.get("category") == self.category
                and isinstance(item.get("category_labels"), dict)
            ):
                label = item["category_labels"].get("en")
                if isinstance(label, str) and label.strip():
                    return label.strip()
        return self.category or ""

    @property
    def is_envelope(self) -> bool:
        """Whether the frozen product lines are one documents envelope.

        Read from the immutable snapshots, never the live catalogue or the
        summary category: an actual-weight child under an envelope root keeps
        that root's key. Rows with no snapshots (fixtures) fall back to the
        summary category.
        """
        products = self.products
        if isinstance(products, list) and products:
            if len(products) != 1 or not isinstance(products[0], dict):
                return False
            return (
                "total_weight_kg" in products[0]
                and products[0]["total_weight_kg"] is None
            )
        return self.category == ParcelRequest.ItemType.DOCUMENTS

    def is_ranking_boost_active(self, *, at=None) -> bool:
        at = at or timezone.now()
        return bool(
            self.ranking_boost_weight > 0
            and self.ranking_boost_expires_at is not None
            and self.ranking_boost_expires_at > at
        )


class ParcelMedia(models.Model):
    """Photo (or future doc) attached to a parcel request.

    `object_key` references an object in MinIO/S3 — Django never stores
    binary bytes (ARCHITECTURE.md §9, §11).

    ``parcel`` is nullable because a V1 item photo is uploaded *before* the
    request it belongs to exists. Phase 8F-B makes one photo of the actual
    item a condition of posting, and the alternative orderings are both worse:
    creating the request first leaves a live, discoverable request with no
    photo whenever the upload then fails, and folding the image into the
    create call would make the strict JSON contract multipart. So the sender
    stages the photo, gets an id, and the create call consumes it inside the
    same transaction that writes the request.

    A staged row therefore has ``parcel IS NULL`` and an ``uploaded_by``; an
    attached row has both. ``idempotency_key`` identifies the *file*, so a
    phone that retries a timed-out upload re-attaches to the row the first
    attempt may already have written instead of leaving a second copy behind.
    """

    class Purpose(models.TextChoices):
        #: The required photograph of the item being sent. Marketplace
        #: evidence of what a traveller is agreeing to carry — emphatically
        #: not identity evidence, and never stored in the KYC bucket.
        ITEM_PHOTO = "item_photo", "Item photo"
        #: Anything the sender adds beyond the required one.
        ATTACHMENT = "attachment", "Attachment"

    parcel = models.ForeignKey(
        ParcelRequest,
        null=True,
        blank=True,
        on_delete=models.CASCADE,
        related_name="media",
    )
    uploaded_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        null=True,
        blank=True,
        on_delete=models.CASCADE,
        related_name="parcel_media",
        help_text="Who uploaded it. Required while the row is still unattached.",
    )
    purpose = models.CharField(
        max_length=16,
        choices=Purpose.choices,
        default=Purpose.ITEM_PHOTO,
        db_index=True,
    )
    idempotency_key = models.CharField(max_length=64, blank=True, default="")
    bucket = models.CharField(max_length=64)
    object_key = models.CharField(max_length=255)
    #: The small square copy lists draw; empty when there is none.
    small_object_key = models.CharField(
        max_length=255, blank=True, default="", db_default=""
    )
    content_type = models.CharField(max_length=64, default="image/jpeg")
    bytes = models.PositiveIntegerField(default=0)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "parcels_media"
        ordering = ["created_at"]
        indexes = [
            models.Index(fields=["parcel", "created_at"], name="parcels_media_idx"),
            models.Index(
                fields=["uploaded_by", "parcel"],
                name="parcels_media_staged_idx",
            ),
        ]
        constraints = [
            models.UniqueConstraint(
                fields=["bucket", "object_key"],
                name="parcels_media_unique_object",
            ),
            #: One retry of one upload is one row. Scoped to the uploader so
            #: two devices cannot collide on a guessed key.
            models.UniqueConstraint(
                fields=["uploaded_by", "idempotency_key"],
                condition=~models.Q(idempotency_key=""),
                name="parcels_media_unique_idempotency",
            ),
            #: A row belongs to somebody: either to a request, or — while it
            #: is still staged — to the sender who uploaded it. Legacy rows
            #: satisfy this through `parcel`.
            models.CheckConstraint(
                condition=(
                    models.Q(parcel__isnull=False)
                    | models.Q(uploaded_by__isnull=False)
                ),
                name="parcels_media_owned",
            ),
        ]

    def __str__(self) -> str:
        owner = f"parcel#{self.parcel_id}" if self.parcel_id else "staged"
        return f"{owner} {self.object_key}"

    @property
    def is_staged(self) -> bool:
        """Uploaded, but not yet consumed by a request."""

        return self.parcel_id is None


class ParcelProof(models.Model):
    """Private product proof, staged before the request exists and attached later.

    Separate from `ParcelMedia`: a proof is evidence for one product line on a
    request, carries the prompt snapshot it answers, and lives in the proof
    store. A staged row has no parcel and no line; an attached row has both.
    """

    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.PROTECT,
        related_name="parcel_proofs",
    )
    parcel = models.ForeignKey(
        ParcelRequest,
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="product_proofs",
    )
    line_index = models.PositiveIntegerField(null=True, blank=True)
    prompt = models.JSONField(default=dict, blank=True)
    bucket = models.CharField(max_length=64)
    object_key = models.CharField(max_length=255, unique=True)
    mime_type = models.CharField(max_length=64)
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)

    class Meta:
        db_table = "parcels_proof"
        ordering = ["created_at"]
        constraints = [
            models.CheckConstraint(
                condition=models.Q(line_index__isnull=True)
                | models.Q(line_index__gte=0),
                name="parcels_proof_line_index_nonnegative",
            ),
            models.UniqueConstraint(
                fields=["parcel", "line_index"],
                condition=models.Q(parcel__isnull=False, line_index__isnull=False),
                name="parcels_proof_unique_parcel_line",
            ),
            models.CheckConstraint(
                condition=(
                    (models.Q(parcel__isnull=True) & models.Q(line_index__isnull=True))
                    | (
                        models.Q(parcel__isnull=False)
                        & models.Q(line_index__isnull=False)
                    )
                ),
                name="parcels_proof_stage_coherence",
            ),
        ]

    def __str__(self) -> str:
        return f"proof#{self.pk or 'staged'}"

    def clean(self):
        super().clean()
        if not isinstance(self.prompt, dict):
            raise ValidationError({"prompt": "Prompt must be a JSON object."})

    def save(self, *args, **kwargs):
        self.full_clean()
        return super().save(*args, **kwargs)
