from __future__ import annotations

from decimal import Decimal

from django.contrib.auth import get_user_model
from django.utils import timezone
from rest_framework import serializers

from apps.accounts.blocks import blocked_between
from apps.locations.models import Location, Place
from apps.locations.serializers import (
    PrivateLocationSerializer,
    PublicLocationSerializer,
)

from . import tracking
from .models import (
    CATEGORIES_NEEDING_SIZE,
    DeliveryRequest,
    ParcelMedia,
    ParcelRequest,
)


class ParcelMediaSerializer(serializers.ModelSerializer):
    """Public parcel media metadata.

    We deliberately do NOT expose `bucket` or `object_key` — those are
    internal storage paths. Bytes are reached only through
    `GET /api/parcels/<id>/media/<media_id>/url`, which authorises the caller
    and answers with a short-lived signed URL; the client never sees the raw
    S3 key and the bucket is never public.
    """

    class Meta:
        model = ParcelMedia
        fields = ("id", "purpose", "content_type", "bytes", "created_at")
        read_only_fields = fields


def validate_route_places(pickup_place: Place, delivery_place: Place) -> None:
    """The place rules every parcel write shares: create, and the sender's update."""

    for field, place in (
        ("pickup_place_id", pickup_place),
        ("delivery_place_id", delivery_place),
    ):
        if place.place_type not in {
            Place.PlaceType.LOCALITY,
            Place.PlaceType.AIRPORT,
        }:
            raise serializers.ValidationError({field: "Choose a locality or airport."})
        if place.resolve_matching_locality() is None:
            raise serializers.ValidationError(
                {field: "This place is temporarily unavailable for matching."}
            )
    if pickup_place.pk == delivery_place.pk:
        raise serializers.ValidationError(
            {"delivery_place_id": "Pickup and delivery places must differ."}
        )


def validate_ready_window(ready_start, ready_end, deadline) -> None:
    """The window rules every parcel write shares: create, and the sender's update."""

    if ready_start >= ready_end:
        raise serializers.ValidationError(
            {"ready_window_end": "Ready window end must be after its start."}
        )
    if ready_end > deadline:
        raise serializers.ValidationError(
            {"deadline_at": "Deadline must be at or after the ready window end."}
        )
    if deadline <= timezone.now():
        raise serializers.ValidationError(
            {"deadline_at": "Deadline must be in the future."}
        )


def validate_category_facts(category: str | None, attrs: dict) -> None:
    """The category rules every parcel write shares: create, and the draft quote.

    A documents envelope has no weight or dimensions of its own. Every other
    category declares a weight, and a box or electronics also declares its
    size: pricing charges the space it takes, not only its weight. Clothing
    and Other keep the size optional (all three or none): the app asks whether
    the item is packed in a box, but the server cannot verify packaging, so it
    accepts both answers. One helper so the create contract and the draft
    quote cannot disagree.
    """

    errors = {}
    if category == ParcelRequest.ItemType.DOCUMENTS:
        if attrs.get("actual_weight_kg") is not None:
            errors["actual_weight_kg"] = serializers.ErrorDetail(
                "A documents request has no weight.",
                code="documents_have_no_weight",
            )
        for field in ("length_cm", "width_cm", "height_cm"):
            if attrs.get(field) is not None:
                errors[field] = serializers.ErrorDetail(
                    "A documents request has no dimensions.",
                    code="documents_have_no_dimensions",
                )
    else:
        if attrs.get("actual_weight_kg") is None:
            errors["actual_weight_kg"] = serializers.ErrorDetail(
                "This field is required.", code="required"
            )
        dimensions = [
            attrs.get(name) for name in ("length_cm", "width_cm", "height_cm")
        ]
        present = [value for value in dimensions if value is not None]
        if category in CATEGORIES_NEEDING_SIZE and not present:
            errors["dimensions"] = serializers.ErrorDetail(
                "A box or electronics needs its size: length, width and height.",
                code="dimensions_required",
            )
        elif present and len(present) != 3:
            # A partial set is not a volume: pricing and capacity read three
            # sides or none.
            errors["dimensions"] = (
                "Enter length, width and height together, or leave all "
                "three empty."
            )
    if errors:
        raise serializers.ValidationError(errors)


class DeliveryV1CreateSerializer(serializers.Serializer):
    """Canonical geography write contract for every new V1 request.

    ``*_location_id`` is optional preferred-point detail scoped to the
    required catalogue Place. Existing schema-2 rows remain readable, but this
    active write contract never creates another location-only record.
    """

    idempotency_key = serializers.CharField(max_length=64, required=False)
    previous: ParcelRequest | None = None

    pickup_place_id = serializers.PrimaryKeyRelatedField(
        source="pickup_place",
        queryset=Place.objects.filter(active=True),
        required=True,
        allow_null=False,
    )
    delivery_place_id = serializers.PrimaryKeyRelatedField(
        source="delivery_place",
        queryset=Place.objects.filter(active=True),
        required=True,
        allow_null=False,
    )

    pickup_location_id = serializers.PrimaryKeyRelatedField(
        source="pickup_location",
        queryset=Location.objects.all(),
        required=False,
        allow_null=True,
    )
    delivery_location_id = serializers.PrimaryKeyRelatedField(
        source="delivery_location",
        queryset=Location.objects.all(),
        required=False,
        allow_null=True,
    )
    ready_window_start = serializers.DateTimeField()
    ready_window_end = serializers.DateTimeField()
    deadline_at = serializers.DateTimeField()
    #: Required for every physical parcel and refused for documents, which are
    #: priced and stored with the policy's weight step (see `validate`).
    actual_weight_kg = serializers.DecimalField(
        max_digits=6,
        decimal_places=2,
        min_value=Decimal("0.01"),
        max_value=Decimal("100.00"),
        required=False,
        allow_null=True,
    )
    # Optional since Phase 8F-B. A sender who has not measured the box must
    # still be able to post; weight is the required physical fact. Supplying
    # one measurement without the other two is still refused, because pricing
    # and capacity read a volume, not a side.
    length_cm = serializers.DecimalField(
        max_digits=6,
        decimal_places=2,
        min_value=Decimal("0.01"),
        max_value=Decimal("500.00"),
        required=False,
        allow_null=True,
    )
    width_cm = serializers.DecimalField(
        max_digits=6,
        decimal_places=2,
        min_value=Decimal("0.01"),
        max_value=Decimal("500.00"),
        required=False,
        allow_null=True,
    )
    height_cm = serializers.DecimalField(
        max_digits=6,
        decimal_places=2,
        min_value=Decimal("0.01"),
        max_value=Decimal("500.00"),
        required=False,
        allow_null=True,
    )
    declared_value_eur_cents = serializers.IntegerField(
        min_value=0,
        max_value=100_000_000,
    )
    # The sender's non-binding posted intent. The authoritative reward is the
    # Offer's server-validated `traveler_reward_minor`; naming this
    # `traveler_reward_*` made it read like a second source of truth.
    sender_proposed_reward_eur_cents = serializers.IntegerField(
        source="traveler_reward_eur_cents",
        min_value=1,
        max_value=100_000_000,
    )
    #: J2. The posting deposit the sender chose, if they chose one. Omitting it
    #: takes the server's recommendation. Bounds are the server's.
    posting_deposit_eur_cents = serializers.IntegerField(
        required=False,
        min_value=1,
        max_value=100_000_000,
    )
    title = serializers.CharField(max_length=160, trim_whitespace=True)
    #: Optional for every category (owner decision, 2026-12-02); the app no
    #: longer asks for it. The title is the "What's inside?" line and
    #: `handling_notes` is the optional note for the traveler.
    description = serializers.CharField(
        max_length=2000,
        trim_whitespace=True,
        required=False,
        allow_blank=True,
        default="",
    )
    category = serializers.ChoiceField(choices=ParcelRequest.ItemType.choices)
    handling_notes = serializers.CharField(
        max_length=2000,
        required=False,
        allow_blank=True,
        default="",
    )
    fragile = serializers.BooleanField(required=False, default=False)
    #: The required photograph of the item, staged by
    #: `POST /api/parcels/media` and consumed here. Required since Phase 8F-B:
    #: a traveller agrees to carry a physical object, and a category alone is
    #: not a description of one. Enforcement lives on the server, so
    #: a stale or hostile client cannot post without it.
    #:
    #: The queryset is deliberately every staged item photo rather than only
    #: this caller's: narrowing it here would answer an unowned id with
    #: "invalid pk", which tells an attacker nothing but also tells an honest
    #: sender nothing. Ownership is checked in `validate` with its own message.
    item_photo_media_id = serializers.PrimaryKeyRelatedField(
        source="item_photo_media",
        queryset=ParcelMedia.objects.filter(
            purpose=ParcelMedia.Purpose.ITEM_PHOTO
        ),
        required=True,
        allow_null=False,
    )
    target_traveler_id = serializers.PrimaryKeyRelatedField(
        source="target_traveler",
        queryset=get_user_model().objects.all(),
        required=False,
        allow_null=True,
    )
    description_is_accurate = serializers.BooleanField()
    item_is_legal = serializers.BooleanField()
    no_prohibited_goods = serializers.BooleanField()
    declared_value_is_accurate = serializers.BooleanField()
    customs_responsibilities_understood = serializers.BooleanField()
    commercial_assent = serializers.JSONField(required=False)

    def validate(self, attrs: dict) -> dict:
        unexpected = set(self.initial_data) - set(self.fields)
        if unexpected:
            raise serializers.ValidationError(
                {
                    field: "This field is not accepted by the V1 delivery contract."
                    for field in sorted(unexpected)
                }
            )
        request = self.context["request"]
        pickup_place = attrs.get("pickup_place")
        delivery_place = attrs.get("delivery_place")
        pickup = attrs.get("pickup_location")
        delivery = attrs.get("delivery_location")
        validate_route_places(pickup_place, delivery_place)

        # A parcel owner receives exact nested location data. Requiring ownership
        # here prevents a sender from using a guessed Location ID to disclose
        # another user's private address through the parcel response.
        location_errors = {}
        if pickup is not None and pickup.owner_id != request.user.id:
            location_errors["pickup_location_id"] = (
                "Pickup location must belong to the authenticated sender."
            )
        if delivery is not None and delivery.owner_id != request.user.id:
            location_errors["delivery_location_id"] = (
                "Delivery location must belong to the authenticated sender."
            )
        if location_errors:
            raise serializers.ValidationError(location_errors)
        if pickup is not None and delivery is not None and pickup.pk == delivery.pk:
            raise serializers.ValidationError(
                {"delivery_location_id": "Pickup and delivery locations must differ."}
            )
        for field, location, place in (
            ("pickup_location_id", pickup, pickup_place),
            ("delivery_location_id", delivery, delivery_place),
        ):
            if location is not None and location.canonical_place_id != place.pk:
                raise serializers.ValidationError(
                    {field: "Preferred point must belong to the selected place."}
                )

        # A committed retry has already consumed its photo and its deadline
        # may now have passed. The view requires an exact match of all inputs.
        if key := attrs.get("idempotency_key"):
            self.previous = ParcelRequest.objects.filter(
                sender=request.user, client_operation_key=key
            ).first()
            if self.previous is not None:
                return attrs

        validate_ready_window(
            attrs["ready_window_start"],
            attrs["ready_window_end"],
            attrs["deadline_at"],
        )

        validate_category_facts(attrs["category"], attrs)

        # The staged photo must be this sender's, and must not already belong
        # to a request. Both checks are the server's, not the client's: the
        # id is a plain integer on the wire and guessing one is cheap.
        photo = attrs["item_photo_media"]
        if photo.uploaded_by_id != request.user.pk:
            raise serializers.ValidationError(
                {
                    "item_photo_media_id": (
                        "This item photo was not uploaded by the authenticated sender."
                    )
                }
            )
        if photo.parcel_id is not None:
            raise serializers.ValidationError(
                {
                    "item_photo_media_id": (
                        "This item photo already belongs to another request. "
                        "Upload the photo again."
                    )
                }
            )

        declaration_fields = (
            "description_is_accurate",
            "item_is_legal",
            "no_prohibited_goods",
            "declared_value_is_accurate",
            "customs_responsibilities_understood",
        )
        declaration_errors = {
            field: "This safety declaration must be confirmed."
            for field in declaration_fields
            if attrs[field] is not True
        }
        if declaration_errors:
            raise serializers.ValidationError(declaration_errors)

        target = attrs.get("target_traveler")
        if target is not None and target.pk == request.user.pk:
            raise serializers.ValidationError(
                {"target_traveler_id": "A sender cannot target their own account."}
            )
        if target is not None and blocked_between(target.pk, request.user.pk):
            raise serializers.ValidationError(
                {"target_traveler_id": "You cannot send a request to this traveler."},
                code="party_blocked",
            )
        return attrs


class ParcelUpdateSerializer(serializers.Serializer):
    """The parcel fields a sender may change while their request is open.

    Every field is optional, and the values not sent keep the parcel's current
    ones. The create contract's rules are applied to the merged result by
    `update_delivery_request`, under the request's lock, so a lone new start is
    still refused when it crosses the current end.
    """

    pickup_place_id = serializers.PrimaryKeyRelatedField(
        source="pickup_place",
        queryset=Place.objects.filter(active=True),
        required=False,
        allow_null=False,
    )
    delivery_place_id = serializers.PrimaryKeyRelatedField(
        source="delivery_place",
        queryset=Place.objects.filter(active=True),
        required=False,
        allow_null=False,
    )
    ready_window_start = serializers.DateTimeField(required=False)
    ready_window_end = serializers.DateTimeField(required=False)
    deadline_at = serializers.DateTimeField(required=False)
    commercial_assent = serializers.JSONField(required=False)

    def validate(self, attrs: dict) -> dict:
        unexpected = set(self.initial_data) - set(self.fields)
        if unexpected:
            raise serializers.ValidationError(
                {
                    field: "This field is not accepted by the V1 delivery contract."
                    for field in sorted(unexpected)
                }
            )
        if not attrs:
            raise serializers.ValidationError("Change at least one field.")
        return attrs


class ParcelRequestSerializer(serializers.ModelSerializer):
    """Read serializer — picks subtype-specific fields off the concrete row."""

    status = serializers.SerializerMethodField()
    tracking_number = serializers.SerializerMethodField()
    sender_id = serializers.IntegerField(source="sender.id", read_only=True)
    target_traveler_id = serializers.IntegerField(read_only=True, allow_null=True)
    media = ParcelMediaSerializer(many=True, read_only=True)
    item_photo_media_id = serializers.SerializerMethodField()

    pickup_location = serializers.SerializerMethodField()
    delivery_location = serializers.SerializerMethodField()
    pickup_place = serializers.SerializerMethodField()
    delivery_place = serializers.SerializerMethodField()
    ready_window_start = serializers.SerializerMethodField()
    ready_window_end = serializers.SerializerMethodField()
    actual_weight_kg = serializers.SerializerMethodField()
    length_cm = serializers.SerializerMethodField()
    width_cm = serializers.SerializerMethodField()
    height_cm = serializers.SerializerMethodField()
    declared_value_eur_cents = serializers.SerializerMethodField()
    sender_proposed_reward_eur_cents = serializers.SerializerMethodField()
    boost_eur_cents = serializers.SerializerMethodField()
    total_offered_reward_eur_cents = serializers.SerializerMethodField()
    title = serializers.SerializerMethodField()
    category = serializers.SerializerMethodField()
    handling_notes = serializers.SerializerMethodField()
    fragile = serializers.SerializerMethodField()
    description_is_accurate = serializers.SerializerMethodField()
    item_is_legal = serializers.SerializerMethodField()
    no_prohibited_goods = serializers.SerializerMethodField()
    declared_value_is_accurate = serializers.SerializerMethodField()
    customs_responsibilities_understood = serializers.SerializerMethodField()

    class Meta:
        model = ParcelRequest
        fields = (
            "id",
            "tracking_number",
            "sender_id",
            "target_traveler_id",
            "kind",
            "item_type",
            "description",
            "deadline_at",
            "status",
            "media",
            "item_photo_media_id",
            "pickup_location",
            "delivery_location",
            "pickup_place",
            "delivery_place",
            "ready_window_start",
            "ready_window_end",
            "actual_weight_kg",
            "length_cm",
            "width_cm",
            "height_cm",
            "declared_value_eur_cents",
            "sender_proposed_reward_eur_cents",
            "boost_eur_cents",
            "total_offered_reward_eur_cents",
            "title",
            "category",
            "handling_notes",
            "fragile",
            "description_is_accurate",
            "item_is_legal",
            "no_prohibited_goods",
            "declared_value_is_accurate",
            "customs_responsibilities_understood",
            "created_at",
            "updated_at",
        )
        read_only_fields = fields

    def to_representation(self, instance: ParcelRequest) -> dict:
        data = super().to_representation(instance)
        # The sender's from creation (spec 16). A traveler learns it from the
        # proposal they are part of, never from the request itself.
        request = self.context.get("request")
        viewer_id = getattr(getattr(request, "user", None), "id", None)
        if viewer_id is None or viewer_id != instance.sender_id:
            data.pop("tracking_number", None)
        return data

    def get_tracking_number(self, obj: ParcelRequest) -> str:
        return tracking.for_request(obj)

    def get_status(self, obj: ParcelRequest) -> str:
        if hasattr(obj, "lifecycle_status"):
            return obj.lifecycle_status
        from .lifecycle import with_lifecycle

        return with_lifecycle(ParcelRequest.objects.filter(pk=obj.pk)).values_list(
            "lifecycle_status", flat=True
        ).get()

    def get_item_photo_media_id(self, obj: ParcelRequest) -> int | None:
        """The primary item photo, named rather than left to be searched for.

        `media` already carries every row with its purpose, but a client that
        has to scan a list to find the one image the request is *about* will
        eventually scan it wrong. Oldest first, matching `Meta.ordering`, so
        the answer is stable across requests.
        """

        for media in obj.media.all():
            if media.purpose == ParcelMedia.Purpose.ITEM_PHOTO:
                return media.pk
        return None

    def _delivery(self, obj: ParcelRequest) -> DeliveryRequest | None:
        if obj.kind != ParcelRequest.Kind.DELIVERY:
            return None
        if isinstance(obj, DeliveryRequest):
            return obj
        try:
            return obj.deliveryrequest
        except DeliveryRequest.DoesNotExist:
            return None

    def _location(self, obj: ParcelRequest, field: str) -> dict | None:
        d = self._delivery(obj)
        location = getattr(d, field, None) if d else None
        if location is None:
            return None
        request = self.context.get("request")
        may_see_exact = False
        if request is not None and request.user.is_authenticated:
            may_see_exact = d.sender_id == request.user.id
            if not may_see_exact:
                # Funding is the privacy boundary. Offer acceptance alone must
                # never disclose a sender's exact pickup/delivery location.
                may_see_exact = any(
                    deal.traveler_id == request.user.id and deal.funded_at is not None
                    for deal in d.deals.all()
                )
        if may_see_exact:
            return PrivateLocationSerializer(location, context=self.context).data
        return PublicLocationSerializer(location, context=self.context).data

    def get_pickup_location(self, obj: ParcelRequest) -> dict | None:
        return self._location(obj, "pickup_location")

    def get_delivery_location(self, obj: ParcelRequest) -> dict | None:
        return self._location(obj, "delivery_location")

    @staticmethod
    def _place_summary(place: Place | None) -> dict | None:
        if place is None:
            return None
        locality = place.resolve_matching_locality()
        return {
            "id": place.pk,
            "name": place.display_name,
            "display_label": place.display_label,
            "place_type": place.place_type,
            "iata_code": place.iata_code or None,
            "country_code": place.country_id,
            "time_zone": place.time_zone,
            "parent_name": (
                place.parent.display_name if place.parent_id and place.parent else None
            ),
            "matching_locality_id": locality.pk if locality else None,
            "matching_locality_name": (
                locality.display_name if locality else None
            ),
        }

    def get_pickup_place(self, obj: ParcelRequest) -> dict | None:
        return self._place_summary(getattr(self._delivery(obj), "pickup_place", None))

    def get_delivery_place(self, obj: ParcelRequest) -> dict | None:
        return self._place_summary(getattr(self._delivery(obj), "delivery_place", None))

    def get_ready_window_start(self, obj: ParcelRequest):
        d = self._delivery(obj)
        return d.ready_window_start if d else None

    def get_ready_window_end(self, obj: ParcelRequest):
        d = self._delivery(obj)
        return d.ready_window_end if d else None

    def get_actual_weight_kg(self, obj: ParcelRequest) -> str | None:
        d = self._delivery(obj)
        return str(d.actual_weight_kg) if d and d.actual_weight_kg is not None else None

    def _decimal(self, obj: ParcelRequest, field: str) -> str | None:
        d = self._delivery(obj)
        value = getattr(d, field, None) if d else None
        return str(value) if value is not None else None

    def get_length_cm(self, obj: ParcelRequest) -> str | None:
        return self._decimal(obj, "length_cm")

    def get_width_cm(self, obj: ParcelRequest) -> str | None:
        return self._decimal(obj, "width_cm")

    def get_height_cm(self, obj: ParcelRequest) -> str | None:
        return self._decimal(obj, "height_cm")

    def _delivery_value(self, obj: ParcelRequest, field: str):
        d = self._delivery(obj)
        return getattr(d, field, None) if d else None

    def get_declared_value_eur_cents(self, obj: ParcelRequest) -> int | None:
        return self._delivery_value(obj, "declared_value_eur_cents")

    def get_boost_eur_cents(self, obj: ParcelRequest) -> int:
        """Extra reward the sender has attached to this request. J2."""

        return int(self._delivery_value(obj, "boost_eur_cents") or 0)

    def get_total_offered_reward_eur_cents(self, obj: ParcelRequest) -> int | None:
        """Base reward plus Boost: the number a traveler is actually offered.

        Computed here so no client adds up money. Null only when the request
        carries no posted reward at all, which is a legacy row.
        """

        base = self._delivery_value(obj, "traveler_reward_eur_cents")
        if base is None:
            return None
        return int(base) + int(self._delivery_value(obj, "boost_eur_cents") or 0)

    def get_sender_proposed_reward_eur_cents(self, obj: ParcelRequest) -> int | None:
        """Sender's posted intent only; Offer.traveler_reward_minor is agreed."""

        return self._delivery_value(obj, "traveler_reward_eur_cents")

    def get_title(self, obj: ParcelRequest) -> str | None:
        return self._delivery_value(obj, "title")

    def get_category(self, obj: ParcelRequest) -> str | None:
        return self._delivery_value(obj, "category")

    def get_handling_notes(self, obj: ParcelRequest) -> str | None:
        return self._delivery_value(obj, "handling_notes")

    def get_fragile(self, obj: ParcelRequest) -> bool | None:
        return self._delivery_value(obj, "fragile")

    def get_description_is_accurate(self, obj: ParcelRequest) -> bool | None:
        return self._delivery_value(obj, "description_is_accurate")

    def get_item_is_legal(self, obj: ParcelRequest) -> bool | None:
        return self._delivery_value(obj, "item_is_legal")

    def get_no_prohibited_goods(self, obj: ParcelRequest) -> bool | None:
        return self._delivery_value(obj, "no_prohibited_goods")

    def get_declared_value_is_accurate(self, obj: ParcelRequest) -> bool | None:
        return self._delivery_value(obj, "declared_value_is_accurate")

    def get_customs_responsibilities_understood(
        self, obj: ParcelRequest
    ) -> bool | None:
        return self._delivery_value(obj, "customs_responsibilities_understood")
