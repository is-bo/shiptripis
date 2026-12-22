import logging

from rest_framework import serializers

from apps.accounts.photos import public_photo
from apps.core.storage import store_for_bucket
from apps.core.stored_photos import PHOTO_STORE
from apps.discovery.profiles import is_visible, profiles_enabled_in
from apps.locations.city_names import request_city
from apps.matching.find_travelers import first_name
from apps.parcels.projection import parcel_category, parcel_title

from .models import CHAT_PHOTO_URL_TTL_SECONDS, ChatMessage, ChatMessageReport

logger = logging.getLogger(__name__)


class ChatMessageSerializer(serializers.ModelSerializer):
    """One message. A message staff removed keeps its place in the thread
    with `removed` true, an empty body and no photo: what it held never leaves
    the server again (`apps.chat.moderation`)."""

    sender_id = serializers.IntegerField(read_only=True)
    match_id = serializers.IntegerField(read_only=True)
    body = serializers.SerializerMethodField()
    removed = serializers.SerializerMethodField()
    photo = serializers.SerializerMethodField()
    photo_expired = serializers.SerializerMethodField()

    class Meta:
        model = ChatMessage
        fields = (
            "id",
            "match_id",
            "sender_id",
            "body",
            "removed",
            "photo",
            "photo_expired",
            "client_message_id",
            "created_at",
            "read_at",
        )
        read_only_fields = fields

    def get_body(self, obj) -> str:
        return "" if obj.removed_at is not None else obj.body

    def get_removed(self, obj) -> bool:
        return obj.removed_at is not None

    def get_photo(self, obj) -> dict | None:
        if obj.removed_at is not None or not obj.photo_key:
            return None
        try:
            url = store_for_bucket(obj.photo_bucket, default=PHOTO_STORE).presigned_get(
                obj.photo_key, expires_in=CHAT_PHOTO_URL_TTL_SECONDS
            )
        except Exception:  # noqa: BLE001 - logged; never break thread reads
            logger.exception("chat photo presign failed", extra={"message_id": obj.pk})
            return None
        return {"url": url, "width": obj.photo_width, "height": obj.photo_height}

    def get_photo_expired(self, obj) -> bool:
        return bool(not obj.photo_key and obj.photo_width is not None)


class ChatReportSerializer(serializers.Serializer):
    """A member's report on a message they received, and whether to block."""

    reason = serializers.ChoiceField(choices=ChatMessageReport.Reason.choices)
    note = serializers.CharField(
        required=False, allow_blank=True, max_length=500, default=""
    )
    block = serializers.BooleanField(required=False, default=False)


class ChatSendSerializer(serializers.Serializer):
    """Validate an inbound message. `body` is trimmed; empty is rejected unless a photo is attached."""

    body = serializers.CharField(
        max_length=2000,
        trim_whitespace=True,
        required=False,
        allow_blank=True,
        default="",
    )
    client_message_id = serializers.UUIDField(required=False)

    def validate_body(self, value: str) -> str:
        if not self.context.get("has_photo") and not value:
            raise serializers.ValidationError("This field may not be blank.")
        return value

    def validate(self, attrs):
        if not self.context.get("has_photo") and not attrs.get("body"):
            raise serializers.ValidationError({"body": ["This field is required."]})
        return attrs


class ChatThreadSerializer(serializers.Serializer):
    """One row in the Mailroom inbox: a funded match the viewer can open.

    Read-only projection. The view annotates `last_body` / `last_at` / `unread`
    and passes the viewer via context so we can name the *other* party. There
    is no thread table — a Match is the thread (see ChatMessage docstring).

    A thread stays listed once its Deal is funded, including after the Deal
    closes, because a completed or cancelled delivery is exactly when someone
    needs to re-read what was agreed. `can_send` tells the client whether the
    composer should be live or the thread rendered read-only, so the client
    never has to infer that from a 402.

    `counterparty_photo` is `public_photo` of the other person, `{url, version}`
    or null (spec 21.2): no photo, a photo staff removed, a banned, deactivated
    or deleted account. A blocked or closed thread keeps it, because it keeps
    the name. The signed URL is built here, per request, and never enters a
    message payload or a published event.
    """

    match_id = serializers.IntegerField(source="id", read_only=True)
    deal_id = serializers.SerializerMethodField()
    counterparty_id = serializers.SerializerMethodField()
    counterparty_name = serializers.SerializerMethodField()
    counterparty_photo = serializers.SerializerMethodField()
    counterparty_profile_id = serializers.SerializerMethodField()
    viewer_role = serializers.SerializerMethodField()
    parcel = serializers.SerializerMethodField()
    pickup_city = serializers.SerializerMethodField()
    delivery_city = serializers.SerializerMethodField()
    status = serializers.CharField(read_only=True)
    can_send = serializers.SerializerMethodField()
    last_message = serializers.SerializerMethodField()
    last_message_removed = serializers.SerializerMethodField()
    has_photo = serializers.SerializerMethodField()
    counterparty_deleted = serializers.SerializerMethodField()
    blocked_by_me = serializers.BooleanField(source="blocked_by_viewer", read_only=True)
    last_message_at = serializers.DateTimeField(source="last_at", read_only=True)
    unread_count = serializers.IntegerField(source="unread", read_only=True)

    def get_deal_id(self, obj):
        deal = getattr(obj, "_prefetched_deal", None)
        return deal.id if deal is not None else None

    def get_can_send(self, obj) -> bool:
        # The view has already resolved this per row through the single
        # `chat_eligibility` helper; recomputing here would double the query
        # count for no benefit.
        return bool(getattr(obj, "_can_send", False))

    def _viewer_id(self) -> int:
        return self.context["viewer_id"]

    def _counterparty(self, obj):
        return obj.traveler if self._viewer_id() == obj.sender_id else obj.sender

    def _delivery(self, obj):
        return getattr(obj.parcel, "deliveryrequest", None)

    def get_viewer_role(self, obj) -> str:
        return "sender" if self._viewer_id() == obj.sender_id else "traveler"

    def get_parcel(self, obj) -> dict:
        delivery = self._delivery(obj)
        return {
            "title": parcel_title(delivery),
            "category": parcel_category(delivery),
        }

    def get_pickup_city(self, obj) -> str:
        return request_city(self._delivery(obj), "pickup_place", "pickup_location")

    def get_delivery_city(self, obj) -> str:
        return request_city(
            self._delivery(obj), "delivery_place", "delivery_location"
        )

    def get_counterparty_id(self, obj) -> int:
        return self._counterparty(obj).id

    def get_counterparty_name(self, obj) -> str:
        return first_name(self._counterparty(obj).full_name)

    def get_counterparty_photo(self, obj) -> dict | None:
        return public_photo(self._counterparty(obj))

    def get_counterparty_deleted(self, obj) -> bool:
        """The other member deleted their account; the app names them so."""

        return self._counterparty(obj).deleted_at is not None

    def get_counterparty_profile_id(self, obj) -> str | None:
        """The other member's public profile id while it is visible and the
        pair is not blocked; read from the joined profile, no query per row."""

        member = self._counterparty(obj)
        profile = getattr(member, "public_profile", None)
        if (
            not is_visible(profile, profiles_enabled=profiles_enabled_in(self.context))
            or member.deleted_at is not None
            or getattr(obj, "parties_blocked", False)
        ):
            return None
        return str(profile.public_id)

    def get_last_message(self, obj) -> str | None:
        return "" if obj.last_removed else obj.last_body

    def get_last_message_removed(self, obj) -> bool:
        return bool(obj.last_removed)

    def get_has_photo(self, obj) -> bool:
        return bool(not obj.last_removed and obj.last_photo_key)
