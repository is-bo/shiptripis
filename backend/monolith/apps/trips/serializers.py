from __future__ import annotations

from decimal import Decimal

from django.db import transaction
from django.utils import timezone
from rest_framework import serializers

from apps.accounts.photos import public_photo
from apps.locations.models import Location, Place, SeaCrossing
from apps.locations.serializers import PublicLocationSerializer
from apps.matching.find_travelers import name_seen_by
from apps.matching.public_contract import distance_band
from apps.parcels.catalogue import category_tree, effective_weight
from apps.parcels.models import ParcelCategory
from apps.routing.geometry import GeoPoint
from apps.routing.providers import RouteProviderError, get_route_provider

from .models import (
    Journey,
    JourneyLeg,
    JourneyLegProof,
    JourneyLegProgress,
    JourneyStopDetail,
)
from .constraints import (
    DEPARTURE_NOT_FUTURE_CODE,
    DEPARTURE_NOT_FUTURE_MESSAGE,
    MAX_HANDOVER_NOTE_LENGTH,
    MAX_JOURNEY_LEG_CAPACITY_KG,
    MAX_JOURNEY_LEG_CAPACITY_PARCELS,
    MAX_JOURNEY_LEG_CAPACITY_VOLUME_L,
    first_departure_is_future,
)
from .proofs import leg_proof_state, leg_requires_proof
from .stops import (
    effective_routes,
    effective_stops,
    validate_excluded_routes,
    validate_stops,
)
from .transport_rules import (
    MODE_UNAVAILABLE_CODE,
    check_leg_mode,
    mode_violation_message,
)


class JourneyLegInputSerializer(serializers.Serializer):
    # Present only on an edit, and only for a leg the client believes it is
    # keeping.  Identity is what lets an existing flight leg carry its
    # reviewed proof across a route edit instead of being rebuilt as a new
    # row that quietly loses it.
    id = serializers.IntegerField(
        min_value=1, required=False, allow_null=True, default=None
    )
    position = serializers.IntegerField(min_value=0, required=False)
    mode = serializers.ChoiceField(choices=JourneyLeg.Mode.choices)
    origin_place_id = serializers.PrimaryKeyRelatedField(
        source="origin_place",
        queryset=Place.objects.filter(active=True),
        required=True,
        allow_null=False,
    )
    destination_place_id = serializers.PrimaryKeyRelatedField(
        source="destination_place",
        queryset=Place.objects.filter(active=True),
        required=True,
        allow_null=False,
    )
    # Every optional field carries an explicit default so `validated_data`
    # always describes a whole leg. On an edit that matters: a field the
    # client leaves out has to *clear*, not quietly keep the value it had, or
    # a route with the arrival time removed would still carry yesterday's.
    origin = serializers.PrimaryKeyRelatedField(
        queryset=Location.objects.all(),
        required=False,
        allow_null=True,
        default=None,
    )
    destination = serializers.PrimaryKeyRelatedField(
        queryset=Location.objects.all(),
        required=False,
        allow_null=True,
        default=None,
    )
    depart_at = serializers.DateTimeField()
    # Required since J7B. Matching can only deliver a parcel at the end of a
    # leg whose arrival it knows: `evaluate_compatibility` compares that arrival
    # with the sender's deadline, so a leg written without one was accepted,
    # published and listed, and then silently refused every request that ended
    # there. The column stays nullable for historical rows; new writes may not
    # add another.
    arrive_at = serializers.DateTimeField(
        error_messages={
            "required": (
                "Every leg needs an arrival time so it can be matched with "
                "senders' deadlines."
            ),
            "null": (
                "Every leg needs an arrival time so it can be matched with "
                "senders' deadlines."
            ),
        },
    )
    capacity_kg = serializers.DecimalField(
        max_digits=8,
        decimal_places=2,
        min_value=Decimal("0.01"),
        max_value=MAX_JOURNEY_LEG_CAPACITY_KG,
    )
    # Optional secondary capacity (spec 5.5); left out means "not limited".
    capacity_volume_l = serializers.IntegerField(
        min_value=1,
        max_value=MAX_JOURNEY_LEG_CAPACITY_VOLUME_L,
        required=False,
        allow_null=True,
        default=None,
    )
    capacity_parcels = serializers.IntegerField(
        min_value=1,
        max_value=MAX_JOURNEY_LEG_CAPACITY_PARCELS,
        required=False,
        allow_null=True,
        default=None,
    )
    flight_number = serializers.CharField(
        max_length=16, required=False, allow_blank=True, default=""
    )
    departure_airport_metadata = serializers.JSONField(required=False, default=dict)
    arrival_airport_metadata = serializers.JSONField(required=False, default=dict)

    def validate(self, attrs: dict) -> dict:
        server_route_fields = {
            "distance_meters",
            "route_duration_seconds",
            "route_polyline",
            "route_provider",
            "route_profile",
            "route_captured_at",
            "allowed_detour_meters",
            "route_metadata",
        }
        supplied = server_route_fields.intersection(getattr(self, "initial_data", {}))
        if supplied:
            raise serializers.ValidationError(
                {
                    field: "Route snapshots are calculated and assigned by the server."
                    for field in sorted(supplied)
                }
            )
        origin_place = attrs["origin_place"]
        destination_place = attrs["destination_place"]
        for field, place in (
            ("origin_place_id", origin_place),
            ("destination_place_id", destination_place),
        ):
            if place.place_type not in {
                Place.PlaceType.LOCALITY,
                Place.PlaceType.AIRPORT,
            }:
                raise serializers.ValidationError(
                    {field: "Choose a locality or airport."}
                )
            if place.resolve_matching_locality() is None:
                raise serializers.ValidationError(
                    {field: "This place is temporarily unavailable for matching."}
                )
        if origin_place.pk == destination_place.pk:
            raise serializers.ValidationError(
                {"destination_place_id": "Leg endpoints must differ."}
            )
        arrive_at = attrs.get("arrive_at")
        if arrive_at is not None and arrive_at <= attrs["depart_at"]:
            raise serializers.ValidationError(
                {"arrive_at": "Arrival must be after departure."}
            )
        if attrs["mode"] == JourneyLeg.Mode.FLIGHT:
            if not attrs.get("flight_number", "").strip():
                raise serializers.ValidationError(
                    {"flight_number": "Flight legs require a flight number."}
                )
            if (
                origin_place.place_type != Place.PlaceType.AIRPORT
                or destination_place.place_type != Place.PlaceType.AIRPORT
            ):
                raise serializers.ValidationError(
                    {
                        "origin_place_id": (
                            "Canonical flight legs must start and end at airports."
                        )
                    }
                )
        elif attrs.get("flight_number", "").strip():
            raise serializers.ValidationError(
                {
                    "flight_number": (
                        "Sea legs cannot have a flight number."
                        if attrs["mode"] == JourneyLeg.Mode.SEA
                        else "Drive legs cannot have a flight number."
                    )
                }
            )
        return attrs


class JourneyStopInputSerializer(serializers.Serializer):
    """Optional handover options for one stop, by route node position."""

    position = serializers.IntegerField(min_value=0)
    accepts_pickup = serializers.BooleanField(required=False, default=True)
    accepts_dropoff = serializers.BooleanField(required=False, default=True)
    handover_note = serializers.CharField(
        max_length=MAX_HANDOVER_NOTE_LENGTH,
        required=False,
        allow_blank=True,
        default="",
        trim_whitespace=True,
    )
    window_start = serializers.DateTimeField(
        required=False, allow_null=True, default=None
    )
    window_end = serializers.DateTimeField(required=False, allow_null=True, default=None)


class JourneyExcludedRouteInputSerializer(serializers.Serializer):
    """One pickup -> drop-off pair of the route, by stop position."""

    pickup = serializers.IntegerField(min_value=0)
    dropoff = serializers.IntegerField(min_value=0)


class JourneyRouteWriteSerializer(serializers.Serializer):
    """Everything a journey write must agree on, whether new or edited.

    Create and edit validate the identical route contract — connected legs,
    increasing times, canonical endpoints, possible transport modes — because
    an edit that could produce a route creation would refuse is a hole, not a
    convenience.
    """

    start_place_id = serializers.PrimaryKeyRelatedField(
        source="start_place",
        queryset=Place.objects.filter(active=True),
        required=True,
        allow_null=False,
    )
    destination_place_id = serializers.PrimaryKeyRelatedField(
        source="destination_place",
        queryset=Place.objects.filter(active=True),
        required=True,
        allow_null=False,
    )
    start_location = serializers.PrimaryKeyRelatedField(
        queryset=Location.objects.all(), required=False, allow_null=True
    )
    destination_location = serializers.PrimaryKeyRelatedField(
        queryset=Location.objects.all(), required=False, allow_null=True
    )
    notes = serializers.CharField(
        required=False, allow_blank=True, max_length=2000, default=""
    )
    legs = JourneyLegInputSerializer(many=True, allow_empty=False, max_length=20)
    # L3A. Each is part of the whole route the client sends, so leaving one
    # out of an edit restores its default, exactly as a left-out leg field
    # clears.
    stops = JourneyStopInputSerializer(
        many=True, required=False, default=list, max_length=21
    )
    refused_categories = serializers.ListField(
        child=serializers.CharField(max_length=32),
        required=False,
        default=list,
    )
    category_exceptions = serializers.DictField(required=False, default=dict)
    accepts_fragile = serializers.BooleanField(required=False, default=True)
    # T2. The routes the trip refuses and its biggest accepted parcel, part of
    # the whole route like the options above. 21 stops make 210 ordered pairs.
    excluded_routes = JourneyExcludedRouteInputSerializer(
        many=True, required=False, default=list, max_length=210
    )
    max_parcel_size = serializers.ChoiceField(
        choices=Journey.ParcelSize.choices,
        required=False,
        allow_null=True,
        default=None,
    )

    def _validate_categories(self, attrs: dict) -> None:
        # One read of the active catalogue decides both lists: refused entries
        # are root keys, exceptions are active child keys mapped to accept or
        # decline.
        tree = category_tree()
        active_roots = {root.key for root, _ in tree}
        refused = sorted(set(attrs.get("refused_categories") or []))
        unknown = sorted(set(refused) - active_roots)
        if unknown:
            raise serializers.ValidationError(
                {"refused_categories": f"Unknown category: {', '.join(unknown)}."}
            )
        active_children = {child.key for _, children in tree for child in children}
        exceptions = attrs.get("category_exceptions") or {}
        invalid = sorted(
            key for key, value in exceptions.items() if not isinstance(value, bool)
        )
        if invalid:
            raise serializers.ValidationError(
                {
                    "category_exceptions": (
                        "Category exceptions must be true or false: "
                        f"{', '.join(invalid)}."
                    )
                }
            )
        unknown_children = sorted(set(exceptions) - active_children)
        if unknown_children:
            raise serializers.ValidationError(
                {
                    "category_exceptions": (
                        f"Unknown child category: {', '.join(unknown_children)}."
                    )
                }
            )
        normalized = {key: exceptions[key] for key in sorted(exceptions)}
        refused_set = set(refused)
        allowed = False
        for root, children in tree:
            root_mode, _ = effective_weight(root)
            if root.key not in refused_set and (
                not children
                or root_mode == ParcelCategory.WeightMode.ENVELOPE
            ):
                allowed = True
                break
            if any(
                normalized.get(child.key, root.key not in refused_set)
                for child in children
            ):
                allowed = True
                break
        if not allowed:
            message = "A journey must accept at least one kind of item."
            fields = [
                field
                for field, supplied in (
                    ("refused_categories", bool(refused)),
                    ("category_exceptions", bool(normalized)),
                )
                if supplied
            ]
            raise serializers.ValidationError(
                {field: message for field in fields or ["refused_categories"]}
            )
        attrs["refused_categories"] = refused
        attrs["category_exceptions"] = normalized

    @staticmethod
    def _matching_place_id(place: Place) -> int | None:
        locality = place.resolve_matching_locality()
        return locality.pk if locality is not None else None

    def _validate_location_access(self, locations: set[Location]) -> None:
        request = self.context.get("request")
        user_id = getattr(getattr(request, "user", None), "pk", None)
        inaccessible = [
            location.pk
            for location in locations
            if location.owner_id is not None and location.owner_id != user_id
        ]
        if inaccessible:
            raise serializers.ValidationError(
                {"locations": ("Private locations may only be used by their owner.")}
            )

    def validate(self, attrs: dict) -> dict:
        self._validate_categories(attrs)
        server_route_fields = {
            "distance_meters",
            "route_duration_seconds",
            "route_polyline",
            "route_provider",
            "route_profile",
            "route_captured_at",
            "allowed_detour_meters",
            "route_metadata",
        }
        raw_legs = self.initial_data.get("legs", [])
        for index, raw_leg in enumerate(raw_legs):
            supplied = server_route_fields.intersection(raw_leg)
            if supplied:
                raise serializers.ValidationError(
                    {
                        "legs": {
                            index: {
                                field: (
                                    "Route snapshots are calculated and assigned "
                                    "by the server."
                                )
                                for field in sorted(supplied)
                            }
                        }
                    }
                )
        start_place = attrs["start_place"]
        destination_place = attrs["destination_place"]
        start_location = attrs.get("start_location")
        destination_location = attrs.get("destination_location")
        for field, place in (
            ("start_place_id", start_place),
            ("destination_place_id", destination_place),
        ):
            if place.place_type not in {
                Place.PlaceType.LOCALITY,
                Place.PlaceType.AIRPORT,
            }:
                raise serializers.ValidationError(
                    {field: "Choose a locality or airport."}
                )
            if self._matching_place_id(place) is None:
                raise serializers.ValidationError(
                    {field: "Place is unavailable for matching."}
                )
        if start_place.pk == destination_place.pk:
            raise serializers.ValidationError(
                {"destination_place_id": "Journey endpoints must differ."}
            )

        legs = attrs["legs"]
        positions = [leg.get("position", index) for index, leg in enumerate(legs)]
        if sorted(positions) != list(range(len(legs))):
            raise serializers.ValidationError(
                {"legs": "Leg positions must be unique, contiguous, and start at zero."}
            )
        for index, leg in enumerate(legs):
            leg["position"] = positions[index]
        legs.sort(key=lambda leg: leg["position"])

        # Every route write must avoid stale inventory; publication rechecks
        # the same boundary under the journey lock after request processing.
        if not first_departure_is_future(legs[0]["depart_at"]):
            raise serializers.ValidationError(
                {
                    "code": DEPARTURE_NOT_FUTURE_CODE,
                    "legs": {
                        0: {"depart_at": DEPARTURE_NOT_FUTURE_MESSAGE},
                    },
                }
            )

        if self._matching_place_id(legs[0]["origin_place"]) != self._matching_place_id(
            start_place
        ) or self._matching_place_id(
            legs[-1]["destination_place"]
        ) != self._matching_place_id(destination_place):
            raise serializers.ValidationError(
                {"legs": "First and last leg must match the journey endpoints."}
            )

        for index in range(1, len(legs)):
            previous = legs[index - 1]
            current = legs[index]
            previous_node = self._matching_place_id(previous["destination_place"])
            current_node = self._matching_place_id(current["origin_place"])
            if previous_node != current_node:
                raise serializers.ValidationError(
                    {"legs": "Every leg must connect to the next leg."}
                )
            if current["depart_at"] <= previous["depart_at"]:
                raise serializers.ValidationError(
                    {"legs": "Leg departure times must be strictly increasing."}
                )
            if (
                previous.get("arrive_at") is not None
                and current["depart_at"] < previous["arrive_at"]
            ):
                raise serializers.ValidationError(
                    {"legs": "A leg cannot depart before the previous leg arrives."}
                )

        scoped_locations = {
            location
            for location in (start_location, destination_location)
            if location is not None
        }
        scoped_locations.update(
            location
            for leg in legs
            for location in (leg.get("origin"), leg.get("destination"))
            if location is not None
        )
        self._validate_location_access(scoped_locations)
        scoped_pairs = [
            ("start_location", start_location, start_place),
            ("destination_location", destination_location, destination_place),
        ]
        for index, leg in enumerate(legs):
            scoped_pairs.extend(
                (
                    (
                        f"legs.{index}.origin",
                        leg.get("origin"),
                        leg["origin_place"],
                    ),
                    (
                        f"legs.{index}.destination",
                        leg.get("destination"),
                        leg["destination_place"],
                    ),
                )
            )
        invalid = [
            field
            for field, location, place in scoped_pairs
            if location is not None and location.canonical_place_id != place.pk
        ]
        if invalid:
            raise serializers.ValidationError(
                {
                    "locations": (
                        "Every preferred point must belong to its selected "
                        f"canonical place: {', '.join(invalid)}."
                    )
                }
            )
        self._validate_leg_modes(legs)
        attrs["stops"] = validate_stops(attrs.get("stops") or [], legs)
        attrs["excluded_routes"] = validate_excluded_routes(
            attrs.get("excluded_routes") or [], legs, attrs["stops"]
        )
        # Null means "any size", stored as the empty string the column defaults to.
        attrs["max_parcel_size"] = attrs.get("max_parcel_size") or ""
        return attrs

    def _validate_leg_modes(self, legs: list[dict]) -> None:
        """Refuse a mode the geography cannot support.

        Enforced here rather than only in Flutter: a stale build, a replayed
        request or a hand-written client must not be able to publish a road
        leg across the Mediterranean.  The error carries a machine code and
        the leg's position so a client can point at the segment it belongs
        to instead of failing the whole form.
        """

        for leg in legs:
            violation = check_leg_mode(
                position=leg.get("position", 0),
                mode=leg["mode"],
                origin=leg["origin_place"],
                destination=leg["destination_place"],
            )
            if violation is None:
                continue
            raise serializers.ValidationError(
                {
                    "code": MODE_UNAVAILABLE_CODE,
                    "detail": mode_violation_message(violation),
                    **violation.as_payload(),
                }
            )


def _attach_sea_crossing_snapshot(leg: dict) -> None:
    """A sea leg's distance is its crossing's great-circle distance (spec 5.4).

    The write rules have already proved an active crossing joins the two
    ports, so the row exists; it is read again rather than trusted from the
    client, and frozen on the leg so later pricing reads it without a join.
    """

    crossing = SeaCrossing.objects.get(
        origin_locality=leg["origin_place"],
        destination_locality=leg["destination_place"],
    )
    leg.update(
        {
            "distance_meters": crossing.distance_meters,
            "route_provider": "sea_crossing",
            "route_profile": "sea",
            "route_captured_at": timezone.now(),
            "route_metadata": {"sea_crossing_id": crossing.pk},
        }
    )


def _attach_route_snapshots(legs: list[dict]) -> None:
    """Fill each drive and sea leg's server-owned route snapshot, in place.

    Provider failure is not fatal: a road leg without a snapshot is still a
    valid leg, and matching re-derives what it needs.  The client is never
    allowed to supply these fields, which is why they are written here and
    nowhere else.
    """

    provider = get_route_provider(external_call_budget=max(1, len(legs)))
    for leg in legs:
        if leg["mode"] == JourneyLeg.Mode.SEA:
            _attach_sea_crossing_snapshot(leg)
            continue
        if leg["mode"] != JourneyLeg.Mode.DRIVE:
            continue
        try:
            origin = leg.get("origin")
            destination = leg.get("destination")
            if origin is None:
                origin = leg["origin_place"]
            if destination is None:
                destination = leg["destination_place"]
            if origin.latitude is None or destination.latitude is None:
                continue
            route = provider.directions(
                [
                    GeoPoint(
                        float(origin.latitude),
                        float(origin.longitude),
                    ),
                    GeoPoint(
                        float(destination.latitude),
                        float(destination.longitude),
                    ),
                ],
                profile="drive",
            )
        except RouteProviderError:
            continue
        leg.update(
            {
                "distance_meters": route.distance_meters,
                "route_duration_seconds": route.duration_seconds,
                "route_polyline": route.polyline,
                "route_provider": route.provider,
                "route_profile": route.profile,
                "route_captured_at": timezone.now(),
                "route_metadata": {
                    "cache_namespace": provider.cache_namespace,
                    "corridor_points": [
                        {
                            "latitude": point.latitude,
                            "longitude": point.longitude,
                        }
                        for point in route.corridor_points
                    ],
                    "provider_metadata": route.metadata,
                },
            }
        )


class JourneyCreateSerializer(JourneyRouteWriteSerializer):
    """Creates a fresh draft journey and its whole ordered leg chain."""

    # Not part of the route, so an edit never touches it. An app that does not
    # show the choice does not send it, and its trips wait for their traveler.
    auto_publish = serializers.BooleanField(required=False, default=False)

    def create(self, validated_data: dict) -> Journey:
        legs = validated_data.pop("legs")
        stops = validated_data.pop("stops")
        for leg in legs:
            leg.pop("id", None)
        _attach_route_snapshots(legs)
        traveler = self.context["request"].user
        with transaction.atomic():
            journey = Journey.objects.create(
                traveler=traveler,
                status=Journey.Status.DRAFT,
                **validated_data,
            )
            JourneyLeg.objects.bulk_create(
                [JourneyLeg(journey=journey, **leg) for leg in legs]
            )
            JourneyStopDetail.objects.bulk_create(
                [JourneyStopDetail(journey=journey, **stop) for stop in stops]
            )
        return journey


class JourneyUpdateSerializer(JourneyRouteWriteSerializer):
    """Replaces an editable journey's route in one authoritative write.

    The client sends the whole chain, exactly as it does on create, because a
    route is only meaningful as a whole: a stop inserted in the middle changes
    two segments at once, and a patch of one of them describes a route that
    never existed.

    A leg the client means to keep carries its ``id``.  That identity is what
    lets an unchanged flight leg keep its reviewed proof while a materially
    changed one loses it — see :func:`apps.trips.services.replace_journey_route`.
    """

    def validate_legs(self, legs: list[dict]) -> list[dict]:
        journey = self.instance
        if journey is None:
            return legs
        supplied = [leg["id"] for leg in legs if leg.get("id")]
        if len(supplied) != len(set(supplied)):
            raise serializers.ValidationError(
                "The same leg cannot appear twice in one route."
            )
        if supplied:
            owned = set(
                JourneyLeg.objects.filter(journey=journey, pk__in=supplied).values_list(
                    "pk", flat=True
                )
            )
            unknown = sorted(set(supplied) - owned)
            if unknown:
                raise serializers.ValidationError(
                    "These legs do not belong to this journey: "
                    f"{', '.join(str(pk) for pk in unknown)}."
                )
        return legs

    def update(self, instance: Journey, validated_data: dict) -> Journey:
        # Imported here to keep the serializer module free of a service
        # import cycle; the service owns locking and proof consequences.
        from .services import replace_journey_route

        legs = validated_data.pop("legs")
        _attach_route_snapshots(legs)
        result = replace_journey_route(
            journey=instance,
            actor=self.context["request"].user,
            start_place=validated_data["start_place"],
            destination_place=validated_data["destination_place"],
            start_location=validated_data.get("start_location"),
            destination_location=validated_data.get("destination_location"),
            notes=validated_data.get("notes", ""),
            legs=legs,
            stops=validated_data["stops"],
            refused_categories=validated_data["refused_categories"],
            category_exceptions=validated_data["category_exceptions"],
            accepts_fragile=validated_data["accepts_fragile"],
            excluded_routes=validated_data["excluded_routes"],
            max_parcel_size=validated_data["max_parcel_size"],
        )
        self.route_change = result
        return result.journey


class JourneyLegProofSerializer(serializers.ModelSerializer):
    reviewer_id = serializers.IntegerField(read_only=True)

    class Meta:
        model = JourneyLegProof
        fields = (
            "id",
            "kind",
            "content_type",
            "bytes",
            "metadata",
            "status",
            "reviewer_id",
            "reviewed_at",
            "rejection_reason",
            "bucket",
            "object_key",
            "created_at",
            "updated_at",
        )
        read_only_fields = fields

    def to_representation(self, instance: JourneyLegProof) -> dict:
        data = super().to_representation(instance)
        request = self.context.get("request")
        is_owner = (
            request is not None
            and request.user.is_authenticated
            and request.user.pk == instance.leg.journey.traveler_id
        )
        if not is_owner:
            for private_field in (
                "bucket",
                "object_key",
                "metadata",
                "reviewer_id",
                "rejection_reason",
            ):
                data.pop(private_field, None)
        return data


class JourneyLegSerializer(serializers.ModelSerializer):
    origin = PublicLocationSerializer(read_only=True)
    destination = PublicLocationSerializer(read_only=True)
    origin_place = serializers.SerializerMethodField()
    destination_place = serializers.SerializerMethodField()
    proofs = JourneyLegProofSerializer(many=True, read_only=True)
    has_approved_proof = serializers.SerializerMethodField()
    proof_required = serializers.SerializerMethodField()
    proof_state = serializers.SerializerMethodField()

    class Meta:
        model = JourneyLeg
        fields = (
            "id",
            "position",
            "mode",
            "origin",
            "destination",
            "origin_place",
            "destination_place",
            "depart_at",
            "arrive_at",
            "capacity_kg",
            "capacity_volume_l",
            "capacity_parcels",
            "distance_meters",
            "route_duration_seconds",
            "route_polyline",
            "route_provider",
            "route_profile",
            "route_captured_at",
            "allowed_detour_meters",
            "route_metadata",
            "flight_number",
            "departure_airport_metadata",
            "arrival_airport_metadata",
            "has_approved_proof",
            "proof_required",
            "proof_state",
            "proofs",
            "created_at",
            "updated_at",
        )
        read_only_fields = fields

    def get_proof_required(self, obj: JourneyLeg) -> bool:
        return leg_requires_proof(obj)

    def get_proof_state(self, obj: JourneyLeg) -> str:
        """Server-authored, so the app never decides proof from a mode."""

        return leg_proof_state(obj)

    def get_has_approved_proof(self, obj: JourneyLeg) -> bool:
        annotated = getattr(obj, "has_approved_proof_value", None)
        if annotated is not None:
            return annotated
        return any(
            proof.status == JourneyLegProof.Status.APPROVED
            for proof in obj.proofs.all()
        )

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
            "parent_name": (
                place.parent.display_name if place.parent_id and place.parent else None
            ),
            "matching_locality_id": locality.pk if locality else None,
            "matching_locality_name": (
                locality.display_name if locality else None
            ),
            "time_zone": place.time_zone,
        }

    def get_origin_place(self, obj: JourneyLeg) -> dict | None:
        return self._place_summary(obj.origin_place)

    def get_destination_place(self, obj: JourneyLeg) -> dict | None:
        return self._place_summary(obj.destination_place)

    def to_representation(self, instance: JourneyLeg) -> dict:
        data = super().to_representation(instance)
        request = self.context.get("request")
        is_owner = (
            request is not None
            and request.user.is_authenticated
            and request.user.pk == instance.journey.traveler_id
        )
        if not is_owner:
            # A provider route or polyline can contain exact waypoints even
            # when both endpoint serializers are coarse.
            for private_field in (
                "route_polyline",
                "route_metadata",
                "departure_airport_metadata",
                "arrival_airport_metadata",
                "proofs",
            ):
                data.pop(private_field, None)
            # Phase 2B: the routed distance/duration are measured between the
            # leg's *exact* endpoints. Published at metre precision they narrow
            # a coarse endpoint to an arc around the other one, so a viewer who
            # does not own the Journey gets the band instead.
            data.pop("route_duration_seconds", None)
            data["distance_band"] = distance_band(data.pop("distance_meters", None))
        return data


class JourneySerializer(serializers.ModelSerializer):
    status = serializers.SerializerMethodField()

    def get_status(self, obj):
        from .lifecycle import with_lifecycle

        if hasattr(obj, "lifecycle_status"):
            return obj.lifecycle_status
        return (
            with_lifecycle(Journey.objects.filter(pk=obj.pk))
            .values_list("lifecycle_status", flat=True)
            .get()
        )

    traveler_id = serializers.IntegerField(read_only=True)
    traveler_name = serializers.SerializerMethodField()
    traveler_photo = serializers.SerializerMethodField()
    start_location = PublicLocationSerializer(read_only=True)
    destination_location = PublicLocationSerializer(read_only=True)
    start_place = serializers.SerializerMethodField()
    destination_place = serializers.SerializerMethodField()
    legs = JourneyLegSerializer(many=True, read_only=True)
    editable = serializers.SerializerMethodField()
    edit_blocked_code = serializers.SerializerMethodField()
    stops = serializers.SerializerMethodField()
    routes = serializers.SerializerMethodField()
    max_parcel_size = serializers.SerializerMethodField()
    pause = serializers.SerializerMethodField()
    auto_publish = serializers.SerializerMethodField()

    class Meta:
        model = Journey
        fields = (
            "id",
            "traveler_id",
            "traveler_name",
            "traveler_photo",
            "start_location",
            "destination_location",
            "start_place",
            "destination_place",
            "status",
            "published_at",
            "notes",
            "legs",
            "stops",
            "routes",
            "max_parcel_size",
            "refused_categories",
            "category_exceptions",
            "accepts_fragile",
            "pause",
            "auto_publish",
            "editable",
            "edit_blocked_code",
            "created_at",
            "updated_at",
        )
        read_only_fields = fields

    def get_traveler_name(self, obj: Journey) -> str:
        request = self.context.get("request")
        return name_seen_by(request.user if request else None, obj.traveler)

    def get_traveler_photo(self, obj: Journey) -> dict | None:
        """The traveler's public photo (spec 21), the same block every card carries."""

        return public_photo(obj.traveler)

    def _is_owner(self, obj: Journey) -> bool:
        request = self.context.get("request")
        return (
            request is not None
            and request.user.is_authenticated
            and request.user.pk == obj.traveler_id
        )

    def get_stops(self, obj: Journey) -> list[dict]:
        """Every stop with its effective options.

        The handover note and window are handover detail: the owner sees
        them here, and a funded deal's parties see the ones their deal uses
        in that deal's route block. Nobody else sees them anywhere.
        """

        return effective_stops(
            obj,
            legs=list(obj.legs.all()),
            include_handover_detail=self._is_owner(obj),
        )

    def get_routes(self, obj: Journey) -> list[dict]:
        """Every pickup -> drop-off pair with whether this trip carries it."""

        return effective_routes(obj, legs=list(obj.legs.all()))

    def get_max_parcel_size(self, obj: Journey) -> str | None:
        return obj.max_parcel_size or None

    def get_pause(self, obj: Journey) -> dict | None:
        """The owner's view of a pause. A non-owner never sees a paused journey."""

        if not self._is_owner(obj):
            return None
        return {
            "paused": obj.paused_at is not None,
            "paused_at": obj.paused_at.isoformat() if obj.paused_at else None,
            "paused_by_staff": obj.paused_by_staff,
        }

    def get_auto_publish(self, obj: Journey) -> bool | None:
        """The owner's choice; nobody else's business."""

        return obj.auto_publish if self._is_owner(obj) else None

    def get_editability(self):
        """The view's precomputed answer, or nothing for a non-owner.

        Deliberately not computed per row: deciding editability touches deals
        and matches, and doing that inside a hundred-row list serializer is a
        query storm for a field only a detail screen reads.
        """

        return self.context.get("editability")

    def get_editable(self, obj: Journey) -> bool | None:
        del obj
        editability = self.get_editability()
        return None if editability is None else editability.editable

    def get_edit_blocked_code(self, obj: Journey) -> str | None:
        del obj
        editability = self.get_editability()
        if editability is None or editability.editable:
            return None
        return editability.code

    def to_representation(self, instance: Journey) -> dict:
        data = super().to_representation(instance)
        if data.get("editable") is None:
            # A viewer who is not the owner is told nothing about whether the
            # owner could still change it. That is not their business.
            data.pop("editable", None)
            data.pop("edit_blocked_code", None)
        if data.get("pause") is None:
            data.pop("pause", None)
        return data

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
            "parent_name": (
                place.parent.display_name if place.parent_id and place.parent else None
            ),
            "matching_locality_id": locality.pk if locality else None,
            "matching_locality_name": (
                locality.display_name if locality else None
            ),
            "time_zone": place.time_zone,
        }

    def get_start_place(self, obj: Journey) -> dict | None:
        return self._place_summary(obj.start_place)

    def get_destination_place(self, obj: Journey) -> dict | None:
        return self._place_summary(obj.destination_place)


class JourneyLegListSerializer(JourneyLegSerializer):
    """Route facts used by cards, without detail-only evidence and geometry."""

    class Meta(JourneyLegSerializer.Meta):
        fields = tuple(
            field
            for field in JourneyLegSerializer.Meta.fields
            if field
            not in {
                "route_polyline",
                "route_provider",
                "route_profile",
                "route_captured_at",
                "allowed_detour_meters",
                "route_metadata",
                "departure_airport_metadata",
                "arrival_airport_metadata",
                "proofs",
                "created_at",
                "updated_at",
            }
        )
        read_only_fields = fields


class JourneyListSerializer(JourneySerializer):
    """Collection projection sharing Journey's authoritative field helpers."""

    legs = JourneyLegListSerializer(many=True, read_only=True)
    last_progress = serializers.SerializerMethodField()

    class Meta(JourneySerializer.Meta):
        fields = (*JourneySerializer.Meta.fields, "last_progress")
        read_only_fields = fields

    def get_last_progress(self, obj: Journey) -> dict | None:
        from .progress import last_confirmed_progress

        if getattr(obj, "lifecycle_status", obj.status) == Journey.Status.CANCELLED:
            return None
        legs = list(obj.legs.all())
        if not legs:
            return None
        live = {
            (row.leg_id, row.kind): row
            for leg in legs
            for row in leg.progress_reports.all()
            if row.retracted_at is None
        }
        return last_confirmed_progress(legs, live)


class JourneyAutoPublishSerializer(serializers.Serializer):
    """`POST /api/journeys/<id>/auto-publish`."""

    enabled = serializers.BooleanField()


class JourneyProgressReportSerializer(serializers.Serializer):
    """`POST /api/journeys/<id>/legs/<leg_id>/progress`."""

    kind = serializers.ChoiceField(choices=JourneyLegProgress.Kind.choices)


class JourneyEstimateSerializer(serializers.Serializer):
    """`POST /api/journeys/<id>/legs/<leg_id>/estimate`: a new expected time."""

    expected_depart_at = serializers.DateTimeField(required=False)
    expected_arrive_at = serializers.DateTimeField(required=False)

    def validate(self, attrs):
        if not attrs:
            raise serializers.ValidationError(
                {
                    "code": "progress_estimate_empty",
                    "detail": "Send a departure estimate, an arrival estimate, or both.",
                }
            )
        return attrs


class JourneyProgressSnoozeSerializer(serializers.Serializer):
    """`POST .../progress/snooze`: ask one question again later.

    The kind is validated by the service so any wrong value answers the stable
    `progress_kind_not_allowed` code, not a serializer error.
    """

    kind = serializers.CharField(allow_blank=True)


class JourneyReminderAnswerSerializer(serializers.Serializer):
    """`POST /api/journeys/reminder-answer`: a push button's signed answer (R3)."""

    token = serializers.CharField(max_length=512)
    answer = serializers.ChoiceField(choices=("yes", "later"))
