from rest_framework import serializers

from .models import Notification, NotificationPreference, PushDevice


class NotificationSerializer(serializers.ModelSerializer):
    """An inbox row and its text, written by `wording` in the request's language."""

    resolved = serializers.BooleanField(read_only=True, default=False)
    title = serializers.CharField(source="notice.title", read_only=True)
    about = serializers.CharField(source="notice.about", read_only=True)
    next_step = serializers.CharField(source="notice.next_step", read_only=True)

    class Meta:
        model = Notification
        fields = (
            "id",
            "channel",
            "event_id",
            "title",
            "about",
            "next_step",
            "payload",
            "read_at",
            "resolved",
            "created_at",
        )
        read_only_fields = fields


class PushDeviceRegistrationSerializer(serializers.Serializer):
    token = serializers.CharField(write_only=True, min_length=20, max_length=4096)
    installation_id = serializers.UUIDField()
    # The app's own counter for this installation; see PushInstallationBinding.
    binding_sequence = serializers.IntegerField(min_value=1, max_value=2**62)
    platform = serializers.ChoiceField(choices=PushDevice.Platform.choices)
    app_version = serializers.CharField(
        required=False,
        allow_blank=True,
        max_length=32,
        default="",
    )


class PushDeviceSerializer(serializers.ModelSerializer):
    """Safe device receipt; token and fingerprint are intentionally absent."""

    class Meta:
        model = PushDevice
        fields = (
            "id",
            "installation_id",
            "platform",
            "app_version",
            "active",
            "last_seen_at",
            "updated_at",
        )
        read_only_fields = fields


class PushDeviceUnregisterSerializer(serializers.Serializer):
    installation_id = serializers.UUIDField()
    # Optional: an unregister that cannot number itself still switches off
    # its own sign-in's device.
    binding_sequence = serializers.IntegerField(
        min_value=1, max_value=2**62, required=False
    )


class NotificationPreferenceSerializer(serializers.ModelSerializer):
    essential_enabled = serializers.SerializerMethodField()

    class Meta:
        model = NotificationPreference
        fields = (
            "essential_enabled",
            "messages_enabled",
            "marketplace_enabled",
        )
        read_only_fields = ("essential_enabled",)

    def get_essential_enabled(self, _obj) -> bool:
        return True
