"""Member API payloads for Wassla Support (docs/SUPPORT_CHAT_PLAN.md)."""

from __future__ import annotations

from rest_framework import serializers

from apps.core.stored_photos import is_expired, member_view

from .models import SupportMessage


class SupportMessageSerializer(serializers.ModelSerializer):
    """Exact allowlist for one support message. Never exposes the staff author."""

    photo = serializers.SerializerMethodField()
    photo_expired = serializers.SerializerMethodField()
    evidence = serializers.SerializerMethodField()
    button_done = serializers.SerializerMethodField()
    client_message_id = serializers.SerializerMethodField()

    class Meta:
        model = SupportMessage
        fields = (
            "id",
            "from_staff",
            "kind",
            "body",
            "button",
            "deal_id",
            "photo",
            "photo_expired",
            "evidence",
            "button_done",
            "client_message_id",
            "created_at",
            "read_at",
        )
        read_only_fields = fields

    def get_photo(self, obj: SupportMessage) -> dict | None:
        return member_view(obj)

    def get_photo_expired(self, obj: SupportMessage) -> bool:
        return is_expired(obj)

    def get_evidence(self, obj: SupportMessage) -> str | None:
        if obj.evidence_id is not None:
            return "added"
        if obj.evidence_declined_at is not None:
            return "declined"
        if (
            not obj.from_staff
            and obj.photo_key
            and obj.deal_id in self.context["active_dispute_deal_ids"]
        ):
            return "offer"
        return None

    def get_button_done(self, obj: SupportMessage) -> bool:
        return (
            obj.button == SupportMessage.Button.OPEN_DISPUTE
            and obj.deal_id in self.context["any_dispute_deal_ids"]
        )

    def get_client_message_id(self, obj: SupportMessage) -> str | None:
        if obj.from_staff or obj.client_message_id is None:
            return None
        return str(obj.client_message_id)


class SupportSendSerializer(serializers.Serializer):
    """Validate a member send; body length and emptiness are enforced by services."""

    client_message_id = serializers.UUIDField()
    body = serializers.CharField(
        trim_whitespace=True, required=False, allow_blank=True, default=""
    )
    deal_id = serializers.IntegerField(
        min_value=1, required=False, allow_null=True, default=None
    )


class SupportEvidenceSerializer(serializers.Serializer):
    add = serializers.BooleanField()
