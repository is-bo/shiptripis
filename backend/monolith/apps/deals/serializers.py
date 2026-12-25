"""Deal API projections.

Two serializers, for two different jobs.

`DealSummarySerializer` is what a list returns. It stays deliberately cheap: the
Deal's own columns, its frozen terms, its leg allocations, the two parties and
the parcel, all of which the list view joins or prefetches, and its issue flags
annotated on the same query. Nothing here may add a query per row -- the V1
matching regression asserts a bounded query count on `GET /api/deals`, and a
convenience field that costs one query per Deal is exactly how a list endpoint
degrades without anybody noticing.

`DealSerializer` is what the detail endpoint returns, and it is the contract the
Flutter client will build the whole delivery experience on. It carries every
authoritative timestamp the app needs -- pickup, the delivery-code buffer, the
protection deadline, the rating window -- so the client renders countdowns from
server instants and never computes a deadline or an amount of its own.

Both are read-only. A lifecycle field is written by `apps.deals.lifecycle` and
by nothing else, so there is no writable serializer for one anywhere.
"""

from __future__ import annotations

from django.utils import timezone
from rest_framework import serializers

from apps.accounts.photos import public_photo
from apps.core.business_settings import business_settings_in
from apps.core.languages import CommunicationLanguage
from apps.core.party_money import TRAVELER, seen_by, side_of
from apps.core.phase4_policy import Phase4Policy
from apps.discovery.profiles import is_visible, profiles_enabled_in
from apps.locations.city_names import request_city, request_country_code
from apps.locations.models import attach_served_mappings
from apps.matching.find_travelers import name_seen_by, trust_signals
from apps.matching.public_contract import public_terms_snapshot
from apps.parcels import tracking
from apps.parcels.projection import (
    item_photo_media_id,
    parcel_summary,
    traveler_product_lines,
)

from .models import Deal, DealLegAllocation, DealTermsSnapshot
from .recipient import recipient_projection
from .route import funded_route, preload_route_endpoints
from .timeline import deal_timeline


def _viewer_for(serializer_context) -> object | None:
    request = serializer_context.get("request")
    return getattr(request, "user", None)


def _side(deal: Deal, viewer) -> str | None:
    return side_of(
        getattr(viewer, "id", None),
        sender_id=deal.sender_id,
        traveler_id=deal.traveler_id,
    )


def deal_counterparty(deal: Deal, viewer) -> dict:
    """The other party, as the list row and the detail both name them."""

    viewer_id = getattr(viewer, "id", None)
    member = deal.traveler if viewer_id == deal.sender_id else deal.sender
    return {
        "id": member.pk,
        "name": name_seen_by(viewer, member),
        "photo": public_photo(member),
    }


def deal_counterparty_with_profile(deal: Deal, viewer, serializer_context) -> dict:
    """The detail's counterparty, plus their public profile id while it is
    visible, so the client never links to a profile the server would refuse."""

    counterparty = deal_counterparty(deal, viewer)
    member = deal.traveler if counterparty["id"] == deal.traveler_id else deal.sender
    profile = getattr(member, "public_profile", None)
    visible = is_visible(
        profile, profiles_enabled=profiles_enabled_in(serializer_context)
    )
    counterparty["public_profile_id"] = str(profile.public_id) if visible else None
    return counterparty


def deal_parcel(deal: Deal) -> dict:
    return parcel_summary(deal.delivery_request)


def deal_open_issue(deal: Deal) -> bool:
    if hasattr(deal, "has_live_problem"):
        return bool(deal.has_live_problem or deal.has_open_dispute)
    from apps.disputes.models import Dispute
    from apps.problems.models import ShipmentProblem

    return (
        ShipmentProblem.objects.filter(
            deal_id=deal.pk, status__in=ShipmentProblem.LIVE_STATUSES
        ).exists()
        or Dispute.objects.filter(
            deal_id=deal.pk, status__in=Dispute.ACTIVE_STATUSES
        ).exists()
    )


def deal_pickup_city(deal: Deal) -> str:
    return request_city(deal.delivery_request, "pickup_place", "pickup_location")


def deal_delivery_city(deal: Deal) -> str:
    return request_city(deal.delivery_request, "delivery_place", "delivery_location")


def _counterparty_member(deal: Deal, viewer):
    viewer_id = getattr(viewer, "id", None)
    return deal.traveler if viewer_id == deal.sender_id else deal.sender


def _without_position(end: dict | None) -> dict | None:
    """A route end for a list row: the map position stays on the detail."""

    if end is None:
        return None
    return {k: v for k, v in end.items() if k not in ("latitude", "longitude")}


def _member_is_public(member) -> bool:
    return (
        member.is_active
        and not member.is_banned
        and getattr(member, "deleted_at", None) is None
    )


class DealTermsSnapshotSerializer(serializers.ModelSerializer):
    """Both sides' figures; the Deal serializers narrow them to the viewer's."""

    business_settings_version = serializers.IntegerField(
        source="business_settings_version.version", read_only=True, allow_null=True
    )
    policy_snapshot = serializers.SerializerMethodField()
    traveler_total_minor = serializers.IntegerField(read_only=True)
    sender_total_with_boost_minor = serializers.IntegerField(read_only=True)

    class Meta:
        model = DealTermsSnapshot
        fields = (
            "currency",
            "traveler_reward_minor",
            "sender_total_minor",
            "boost_amount_minor",
            "boost_traveler_bonus_minor",
            "traveler_total_minor",
            "sender_total_with_boost_minor",
            "business_settings_version",
            "pricing_version",
            "policy_snapshot",
            "is_legacy",
            "created_at",
        )
        read_only_fields = fields

    def get_policy_snapshot(self, obj: DealTermsSnapshot) -> dict | None:
        # Storage keeps the full business policy, ranking factors and internal
        # compatibility geometry for reproducibility; a Deal party sees only
        # the agreed terms.
        return public_terms_snapshot(obj.policy_snapshot)


class DealLegAllocationSerializer(serializers.ModelSerializer):
    journey_leg_position = serializers.IntegerField(
        source="journey_leg.position", read_only=True
    )

    class Meta:
        model = DealLegAllocation
        fields = (
            "id",
            "journey_leg_id",
            "journey_leg_position",
            "allocated_weight_kg",
            "status",
            "reserved_at",
            "expires_at",
            "released_at",
            "release_reason",
        )
        read_only_fields = fields


#: Every server-authoritative instant the client renders a countdown from. They
#: are listed once and shared by both serializers so a list row and a detail
#: payload can never disagree about which deadlines exist.
LIFECYCLE_TIMESTAMP_FIELDS = (
    "funded_at",
    "agreed_pickup_at",
    "pickup_confirmed_at",
    "delivery_code_available_at",
    "delivery_code_released_at",
    "delivery_confirmed_at",
    "protection_ends_at",
    "rating_window_ends_at",
    "completed_at",
    "cancelled_at",
    # Phase I1A. The frozen scheduled-arrival floor is a Deal column, so a list
    # row carries it for free and cannot disagree with the detail payload.
    "funded_scheduled_arrival_floor_at",
)


class DealSummaryListSerializer(serializers.ListSerializer):
    """The list serializer: batch airports, route endpoints and trust per page."""

    def to_representation(self, data):
        deals = list(data)
        attach_served_mappings(
            place
            for deal in deals
            for place in (
                deal.delivery_request.pickup_place,
                deal.delivery_request.delivery_place,
            )
        )
        preload_route_endpoints(deals)
        viewer = _viewer_for(self.context)
        at = self.context.get("now") or timezone.now()
        active_ids = list(
            dict.fromkeys(
                member.pk
                for deal in deals
                for member in (_counterparty_member(deal, viewer),)
                if _member_is_public(member)
            )
        )
        self.child.context["counterparty_trust"] = (
            trust_signals(active_ids, at=at, side=None) if active_ids else {}
        )
        return super().to_representation(deals)


class DealSummarySerializer(serializers.ModelSerializer):
    """The list projection. Adds no per-row query."""

    agreed_pickup_at = serializers.DateTimeField(source="effective_pickup_at", read_only=True)
    terms = DealTermsSnapshotSerializer(read_only=True)
    leg_allocations = DealLegAllocationSerializer(many=True, read_only=True)
    tracking_number = serializers.SerializerMethodField()
    pickup_city = serializers.SerializerMethodField()
    delivery_city = serializers.SerializerMethodField()
    pickup_country_code = serializers.SerializerMethodField()
    delivery_country_code = serializers.SerializerMethodField()
    legs = serializers.SerializerMethodField()
    counterparty = serializers.SerializerMethodField()
    parcel = serializers.SerializerMethodField()
    open_issue = serializers.SerializerMethodField()
    activity_state = serializers.SerializerMethodField()
    attention = serializers.SerializerMethodField()

    class Meta:
        model = Deal
        list_serializer_class = DealSummaryListSerializer
        fields = (
            "id",
            "tracking_number",
            "accepted_offer_id",
            "match_id",
            "delivery_request_id",
            "journey_id",
            "pickup_city",
            "delivery_city",
            "pickup_country_code",
            "delivery_country_code",
            "counterparty",
            "parcel",
            "legs",
            "sender_id",
            "traveler_id",
            "status",
            "activity_state",
            "is_legacy",
            "cancellation_reason",
            *LIFECYCLE_TIMESTAMP_FIELDS,
            "terms",
            "leg_allocations",
            "created_at",
            "updated_at",
            "attention",
            "open_issue",
        )
        read_only_fields = fields

    def to_representation(self, deal: Deal) -> dict:
        return seen_by(
            _side(deal, _viewer_for(self.context)), super().to_representation(deal)
        )

    def get_tracking_number(self, deal: Deal) -> str:
        return tracking.for_deal(deal)

    def get_pickup_city(self, deal: Deal) -> str:
        return deal_pickup_city(deal)

    def get_delivery_city(self, deal: Deal) -> str:
        return deal_delivery_city(deal)

    def get_pickup_country_code(self, deal: Deal) -> str:
        return request_country_code(
            deal.delivery_request, "pickup_place", "pickup_location"
        )

    def get_delivery_country_code(self, deal: Deal) -> str:
        return request_country_code(
            deal.delivery_request, "delivery_place", "delivery_location"
        )

    def get_legs(self, deal: Deal) -> list[dict] | None:
        route = funded_route(
            deal=deal, viewer_id=getattr(_viewer_for(self.context), "id", None)
        )
        if route is None:
            return None
        by_id = {
            alloc.journey_leg_id: alloc.journey_leg
            for alloc in deal.leg_allocations.all()
            if alloc.journey_leg_id is not None
        }
        legs = []
        for row in route["legs"]:
            if not row.get("carries_parcel"):
                continue
            row = {
                **row,
                "origin": _without_position(row["origin"]),
                "destination": _without_position(row["destination"]),
            }
            if (leg := by_id.get(row["leg_id"])) is not None:
                row["depart_at"] = leg.expected_depart_at or leg.depart_at or row["depart_at"]
                row["arrive_at"] = leg.expected_arrive_at or leg.arrive_at or row["arrive_at"]
            legs.append(row)
        return legs

    def get_counterparty(self, deal: Deal) -> dict:
        viewer = _viewer_for(self.context)
        data = deal_counterparty(deal, viewer)
        member = _counterparty_member(deal, viewer)
        if not _member_is_public(member):
            return {
                **data,
                "rating": None,
                "completed_deliveries": 0,
                "identity_verified": False,
            }
        trust = self.context["counterparty_trust"][member.pk]
        return {
            **data,
            "rating": trust["rating"],
            "completed_deliveries": trust["completed_deliveries"],
            "identity_verified": (
                deal.traveler_verified
                if member.pk == deal.traveler_id
                else deal.sender_verified
            ),
        }

    def get_parcel(self, deal: Deal) -> dict:
        return {
            **deal_parcel(deal),
            "item_photo_media_id": item_photo_media_id(deal.delivery_request),
        }

    def get_open_issue(self, deal: Deal) -> bool:
        return deal_open_issue(deal)

    def get_attention(self, deal: Deal) -> dict:
        """The viewer's pending Deal actions, as the detail would state them.

        K5: the app's "needs your attention" list used to fetch every Deal's
        detail just to read these five booleans -- one request per Deal on
        every Home load. They come from the same functions the detail's
        `handover` and `ratings` blocks use, over live codes and pickup differences
        the list view prefetches and rated-by-role flags it annotates, so the list can
        neither offer an action the detail would refuse nor hide one it would
        allow. Booleans only: no code material, no availability instant.
        """

        from apps.handover.services import handover_permissions_for
        from apps.ratings.services import viewer_can_rate

        request = self.context.get("request")
        viewer_id = getattr(getattr(request, "user", None), "id", None)
        at = self.context.get("now")
        return {
            **handover_permissions_for(deal=deal, viewer_id=viewer_id, at=at),
            "can_rate": viewer_can_rate(deal=deal, viewer_id=viewer_id, at=at),
        }

    def get_activity_state(self, deal: Deal) -> str:
        """Whether this Deal is still a live shipment. Server-owned.

        The client used to answer this from `status` alone and got it wrong for
        every delivered Deal, because `delivery_confirmed` and
        `protection_window` are not finished statuses. `apps.deals.activity`
        owns the rule now, and the list endpoint filters on the same one.
        """

        from .activity import activity_state

        return activity_state(deal)


class DealSerializer(serializers.ModelSerializer):
    """The detail projection: everything one party may know about one Deal.

    The blocks below are computed rather than declared because each of them is
    viewer-dependent. The same Deal serialized for its sender and for its
    traveler is deliberately not the same document: the sender may be told a
    code can be revealed, the traveler may be told a submission would be
    accepted, and neither is ever told anything about the other's secrets.
    """

    agreed_pickup_at = serializers.DateTimeField(source="effective_pickup_at", read_only=True)
    terms = DealTermsSnapshotSerializer(read_only=True)
    leg_allocations = DealLegAllocationSerializer(many=True, read_only=True)
    tracking_number = serializers.SerializerMethodField()
    timeline = serializers.SerializerMethodField()
    recipient = serializers.SerializerMethodField()
    handover = serializers.SerializerMethodField()
    protection = serializers.SerializerMethodField()
    payout_summary = serializers.SerializerMethodField()
    card_charge = serializers.SerializerMethodField()
    dispute = serializers.SerializerMethodField()
    ratings = serializers.SerializerMethodField()
    cancellation = serializers.SerializerMethodField()
    no_show = serializers.SerializerMethodField()
    activity_state = serializers.SerializerMethodField()
    route = serializers.SerializerMethodField()
    tracking = serializers.SerializerMethodField()
    available_actions = serializers.SerializerMethodField()
    server_time = serializers.SerializerMethodField()
    pickup_city = serializers.SerializerMethodField()
    delivery_city = serializers.SerializerMethodField()
    counterparty = serializers.SerializerMethodField()
    parcel = serializers.SerializerMethodField()
    open_issue = serializers.SerializerMethodField()

    def to_representation(self, deal: Deal) -> dict:
        return seen_by(
            _side(deal, _viewer_for(self.context)), super().to_representation(deal)
        )

    def get_tracking_number(self, deal: Deal) -> str:
        return tracking.for_deal(deal)

    def get_pickup_city(self, deal: Deal) -> str:
        return deal_pickup_city(deal)

    def get_delivery_city(self, deal: Deal) -> str:
        return deal_delivery_city(deal)

    def get_counterparty(self, deal: Deal) -> dict:
        return deal_counterparty_with_profile(
            deal, _viewer_for(self.context), self.context
        )

    def get_parcel(self, deal: Deal) -> dict:
        return {
            **deal_parcel(deal),
            "products": traveler_product_lines(deal.delivery_request),
        }

    def get_open_issue(self, deal: Deal) -> bool:
        return deal_open_issue(deal)

    def get_server_time(self, deal):
        from django.utils import timezone
        return timezone.now()

    def get_available_actions(self, deal):
        from apps.disputes.services import can_open_dispute
        return ["open_dispute"] if can_open_dispute(deal=deal, viewer_id=self._viewer_id()) else []

    class Meta:
        model = Deal
        fields = (
            "id",
            "tracking_number",
            "accepted_offer_id",
            "match_id",
            "delivery_request_id",
            "journey_id",
            "pickup_city",
            "delivery_city",
            "counterparty",
            "parcel",
            "sender_id",
            "traveler_id",
            "status",
            "activity_state",
            "is_legacy",
            "cancellation_reason",
            *LIFECYCLE_TIMESTAMP_FIELDS,
            "terms",
            "leg_allocations",
            "timeline",
            "recipient",
            "handover",
            "protection",
            "payout_summary",
            "card_charge",
            "dispute",
            "ratings",
            "cancellation",
            "no_show",
            "route",
            "tracking",
            "available_actions",
            "open_issue",
            "server_time",
            "created_at",
            "updated_at",
        )
        read_only_fields = fields

    # -- viewer -------------------------------------------------------------

    def _viewer_id(self) -> int | None:
        request = self.context.get("request")
        user = getattr(request, "user", None)
        return getattr(user, "id", None)

    # -- computed blocks ----------------------------------------------------

    def get_timeline(self, deal: Deal) -> list[dict]:
        return deal_timeline(deal.events.all())

    def get_recipient(self, deal: Deal) -> dict | None:
        recipient = getattr(deal, "recipient", None)
        return recipient_projection(
            deal=deal,
            recipient=recipient,
            viewer_id=self._viewer_id(),
        )

    def get_handover(self, deal: Deal) -> dict:
        from apps.handover.services import handover_state

        return handover_state(deal=deal, viewer_id=self._viewer_id())

    def get_protection(self, deal: Deal) -> dict:
        """The payout gate, stated in server instants and states.

        Both parties see it. The traveler needs to know when they will be paid
        and the sender needs to know how long their payment stays protected, and
        neither number is something the client should be deriving. The amount is
        the traveler's alone.
        """

        from .arrival import payout_floor_projection

        payout = getattr(deal, "payout", None)
        is_traveler = _side(deal, _viewer_for(self.context)) == TRAVELER
        return {
            "protection_ends_at": deal.protection_ends_at,
            "delivery_confirmed_at": deal.delivery_confirmed_at,
            # Phase I1A: the second constraint on payout timing, and which of
            # the two is binding. The client renders `payout_eligible_from`; it
            # never takes the later of two instants itself.
            "payout_floor": payout_floor_projection(deal=deal),
            "payout": (
                None
                if payout is None
                else {
                    "status": payout.status,
                    **(
                        {"amount_eur_cents": int(payout.amount_eur_cents)}
                        if is_traveler
                        else {}
                    ),
                    "eligible_at": payout.eligible_at,
                    "method": payout.method,
                    "paid_at": payout.paid_at,
                }
            ),
        }

    def get_payout_summary(self, deal):
        if self._viewer_id() != deal.traveler_id:
            return None
        from apps.finance.payout_mobile import payout_status

        payout = getattr(deal, "payout", None)
        return payout_status(payout) if payout else None

    def get_card_charge(self, deal: Deal) -> dict | None:
        if self._viewer_id() != deal.sender_id:
            return None
        from apps.finance.local_currency import card_charge

        return card_charge(
            delivery_request_id=deal.delivery_request_id, sender_id=deal.sender_id
        )

    def get_dispute(self, deal: Deal) -> dict | None:
        from apps.disputes.models import Dispute

        row = (
            Dispute.objects.filter(deal_id=deal.pk)
            .order_by("-opened_at", "-pk")
            .first()
        )
        if row is None:
            return None
        return {
            "id": row.pk,
            "public_reference": str(row.public_reference),
            "status": row.status,
            "category": row.category,
            "opened_at": row.opened_at,
            "opened_by_role": row.opened_by_role,
            "is_active": row.is_active,
            "resolution": row.resolution,
            "resolved_at": row.resolved_at,
        }

    def get_ratings(self, deal: Deal) -> dict:
        from apps.ratings.services import rating_state

        return rating_state(
            deal=deal,
            viewer_id=self._viewer_id(),
            policy=Phase4Policy.from_settings(business_settings_in(self.context)).ratings,
        )

    def get_cancellation(self, deal: Deal) -> dict:
        """Whether a cancel button should exist, without pricing it.

        Pricing a cancellation means reading locked financial state, which a
        serializer has no business doing. `GET /api/deals/<id>/cancellation`
        answers the amounts; this answers whether to offer the action at all.
        """

        from . import lifecycle

        viewer_id = self._viewer_id()
        is_party = viewer_id in (deal.sender_id, deal.traveler_id)
        if not is_party:
            return {"allowed": False, "refusal_code": "not_authorized"}
        if deal.status == Deal.Status.PAYMENT_REQUIRED:
            return {"allowed": True, "mode": "pre_funding", "refusal_code": ""}
        if deal.status in lifecycle.PRE_PICKUP_STATUSES:
            return {"allowed": True, "mode": "after_funding", "refusal_code": ""}
        if deal.pickup_confirmed_at is not None:
            return {
                "allowed": False,
                "mode": "",
                "refusal_code": "cancellation_not_available_after_pickup",
            }
        return {"allowed": False, "mode": "", "refusal_code": "deal_not_cancellable"}

    def get_no_show(self, deal: Deal) -> dict | None:
        if not deal.no_show_party:
            return None
        return {
            "party": deal.no_show_party,
            "recorded_at": deal.no_show_recorded_at,
            "note": deal.no_show_note,
        }


    def get_activity_state(self, deal: Deal) -> str:
        from .activity import activity_state

        return activity_state(deal)

    def get_route(self, deal: Deal) -> dict | None:
        """The funded carrying route, for a Deal party only.

        `None` before funding and for anybody who is not a party. See
        `apps.deals.route` for exactly what is and is not in it.
        """

        from .route import funded_route

        return funded_route(deal=deal, viewer_id=self._viewer_id())

    def get_tracking(self, deal: Deal) -> list[dict] | None:
        """The live progress of the Deal's funded legs, for a Deal party only.

        `None` before funding and for anybody who is not a party. See
        `apps.deals.tracking` for exactly what is and is not in it.
        """

        from .tracking import tracking_for_deal

        return tracking_for_deal(deal=deal, viewer_id=self._viewer_id())


class DealRecipientWriteSerializer(serializers.Serializer):
    """The sender's recipient submission.

    Name and email are required because the delivery-code notification has
    nowhere to go without them. Phone and note are optional and are carried only
    so the traveler can reach the door; neither is ever shown to anyone outside
    the Deal.
    """

    full_name = serializers.CharField(max_length=120, trim_whitespace=True)
    email = serializers.EmailField(max_length=254)
    phone = serializers.CharField(
        max_length=32,
        required=False,
        allow_blank=True,
        default="",
        trim_whitespace=True,
    )
    delivery_note = serializers.CharField(
        max_length=1_000, required=False, allow_blank=True, default=""
    )
    communication_language = serializers.ChoiceField(
        choices=CommunicationLanguage.choices,
        required=False,
    )
