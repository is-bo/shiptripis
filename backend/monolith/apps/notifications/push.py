"""Django-owned push registration, publication, and delivery feedback.

Business code publishes one authoritative notification event. This module
projects eligible per-user deliveries onto the existing ``notif:fcm`` Redis
stream; Firebase HTTP remains the Go notification service's responsibility.
"""

from __future__ import annotations

import json
import logging
from collections import defaultdict
from datetime import timedelta
from typing import Any
from uuid import UUID

import redis
from django.conf import settings
from django.db import IntegrityError, transaction
from django.db.models import Q
from django.utils import timezone

from apps.accounts.locks import lock_account
from apps.accounts.models import SignInSession
from apps.core import channels
from apps.core.languages import normalize_communication_language

from . import wording
from .models import (
    Notification,
    NotificationPreference,
    PushDevice,
    PushInstallationBinding,
)

logger = logging.getLogger(__name__)

_FCM_MAX_TOKENS = 500
_STREAM_MAXLEN = 10_000
_SAFE_DATA_FIELDS = frozenset(
    {
        "alert_id",
        "deal_id",
        "dispute_id",
        "journey_id",
        "leg_id",
        "match_id",
        "message_id",
        "notification_id",
        "offer_id",
        "parcel_id",
        "payment_order_id",
        "problem_id",
        "progress_kind",
        "proof_id",
        "request_id",
        "schedule_change_id",
        "submission_id",
        "thread_id",
        "mode",
    }
)

# Preference category and Android channel of every event that reaches a phone.
# The words live in `wording`. Delivery-code issuance is deliberately absent:
# its event payload can contain the plaintext handover code.
_PUSH_SPECS: dict[str, tuple[str, str]] = {
    channels.PARCEL_CREATED: ("marketplace", "deliveries"),
    channels.PARCEL_CANCELLED: ("essential", "deliveries"),
    channels.PARCEL_DEADLINE_PASSED: ("essential", "deliveries"),
    channels.OFFER_CREATED: ("marketplace", "deliveries"),
    channels.OFFER_UPDATED: ("marketplace", "deliveries"),
    channels.OFFER_RESPONSE_REMINDER: ("marketplace", "deliveries"),
    channels.OFFER_ACCEPTED: ("essential", "deliveries"),
    channels.PAYMENT_CAPTURED: ("essential", "payments"),
    channels.PAYMENT_REFUNDED: ("essential", "payments"),
    channels.PAYMENT_FAILED: ("essential", "payments"),
    channels.MATCH_IN_TRANSIT: ("essential", "deliveries"),
    channels.MATCH_COMPLETED: ("essential", "deliveries"),
    channels.HANDOVER_DELIVERY_CODE_AVAILABLE: ("essential", "deliveries"),
    channels.HANDOVER_DELIVERY_CONFIRMED: ("essential", "deliveries"),
    channels.HANDOVER_PICKUP_DIFFERENCE: ("essential", "deliveries"),
    channels.KYC_STATUS_CHANGED: ("essential", "account"),
    channels.LEG_PROOF_STATUS_CHANGED: ("essential", "account"),
    channels.DEAL_PROGRESS_REPORTED: ("essential", "deliveries"),
    channels.JOURNEY_LEG_REMINDER: ("essential", "deliveries"),
    channels.DEAL_PROBLEM_REPORTED: ("essential", "deliveries"),
    channels.JOURNEY_SCHEDULE_CHANGE_PROPOSED: ("essential", "deliveries"),
    channels.JOURNEY_SCHEDULE_CHANGE_ANSWERED: ("essential", "deliveries"),
    channels.JOURNEY_SCHEDULE_CHANGE_APPLIED: ("essential", "deliveries"),
    channels.JOURNEY_SCHEDULE_CHANGE_WITHDRAWN: ("essential", "deliveries"),
    channels.DEAL_CANCELLED: ("essential", "deliveries"),
    channels.DISPUTE_OPENED: ("essential", "deliveries"),
    channels.DISPUTE_RESOLVED: ("essential", "deliveries"),
    channels.PAYOUT_STATUS_CHANGED: ("essential", "payments"),
    channels.DISCOVERY_ROUTE_ALERT: ("marketplace", "deliveries"),
    channels.DISCOVERY_TRAVELER_INTERESTED: ("marketplace", "deliveries"),
    channels.DISCOVERY_REQUEST_FITS_TRIP: ("marketplace", "deliveries"),
    channels.DISCOVERY_TRIP_FITS_REQUEST: ("marketplace", "deliveries"),
    channels.DISCOVERY_REQUESTS_WAITING: ("marketplace", "deliveries"),
    channels.CHAT_MESSAGE_NEW: ("messages", "messages"),
    channels.SUPPORT_MESSAGE_NEW: ("messages", "messages"),
}


#: The reminders the app draws with answer buttons.
_BUTTONED_REMINDERS = frozenset(
    (kind, mode) for kind in ("departed", "arrived") for mode in ("FLIGHT", "DRIVE", "SEA")
)


def _collapse_key(channel: str, payload: dict[str, Any]) -> str:
    """Which waiting notifications replace one another on a phone that is offline.

    Only the messages of one conversation do: every other notice names its own
    person and parcel, so none may stand in for another.
    """

    if channel == channels.CHAT_MESSAGE_NEW:
        return f"shiptrip_messages.{payload.get('match_id')}"
    return "shiptrip_support" if channel == channels.SUPPORT_MESSAGE_NEW else ""


class PushBindingSuperseded(Exception):
    """A later operation on the installation was already applied, or the app's
    counter collided with one.

    ``current_sequence`` is the newest number the server has seen, so an app
    whose own counter was lost can catch up instead of being refused forever.
    """

    def __init__(self, current_sequence: int) -> None:
        super().__init__(current_sequence)
        self.current_sequence = current_sequence


class PushSessionEnded(Exception):
    """The sign-in the access token names has ended (or was never issued)."""


Operation = PushInstallationBinding.Operation


def _claim_binding_sequence(
    installation_id: UUID,
    sequence: int,
    *,
    operation: str,
    user_id: int,
    session_id: UUID,
    token_fingerprint: str = "",
) -> bool:
    """Record ``sequence`` as the installation's newest operation.

    Runs inside the caller's transaction and holds the installation's row lock
    until it ends, so operations on one installation are applied in the order
    the app numbered them. Raises :class:`PushBindingSuperseded` when a higher
    number was already applied, or when the same number was already used for
    a different operation, account, sign-in or token. Returns True for an
    exact repeat of the operation already recorded at this number, which the
    caller acknowledges without changing anything. Callers check first, under
    the account lock, that ``session_id`` is live.
    """

    identity = {
        "operation": operation,
        "user_id": user_id,
        "session_id": session_id,
        "token_fingerprint": token_fingerprint,
    }
    binding, created = PushInstallationBinding.objects.select_for_update().get_or_create(
        installation_id=installation_id,
        defaults={"sequence": sequence, **identity},
    )
    if created:
        return False
    if sequence < binding.sequence:
        raise PushBindingSuperseded(binding.sequence)
    if sequence == binding.sequence:
        if any(getattr(binding, field) != value for field, value in identity.items()):
            raise PushBindingSuperseded(binding.sequence)
        return True
    binding.sequence = sequence
    for field, value in identity.items():
        setattr(binding, field, value)
    binding.save()
    return False


def register_push_device(
    *,
    user,
    token: str,
    installation_id: UUID,
    platform: str,
    binding_sequence: int,
    session_id,
    app_version: str = "",
) -> PushDevice:
    """Idempotently bind one installation and one current token to ``user``.

    ``session_id`` is the sign-in that registers (the access token's ``sid``).
    It must be live, which is checked under the account lock that ending a
    sign-in also takes: a registration that ran first is switched off by the
    end, and one that runs after it is refused with :class:`PushSessionEnded`.
    Raises :class:`PushBindingSuperseded` when a later operation on the
    installation was already applied (the app moved on, and this request must
    not rebind the phone to ``user``). An exact repeat of the registration the
    installation last recorded returns the binding as it stands.
    """

    fingerprint = PushDevice.fingerprint(token)
    for attempt in range(2):
        try:
            with transaction.atomic():
                lock_account(user)
                session = SignInSession.live(user_id=user.pk, session_id=session_id)
                if session is None:
                    raise PushSessionEnded
                repeat = _claim_binding_sequence(
                    installation_id,
                    binding_sequence,
                    operation=Operation.REGISTER,
                    user_id=user.pk,
                    session_id=session.pk,
                    token_fingerprint=fingerprint,
                )
                if repeat:
                    current = PushDevice.objects.filter(
                        installation_id=installation_id,
                        user=user,
                        session=session,
                        token_fingerprint=fingerprint,
                        binding_sequence=binding_sequence,
                        active=True,
                    ).first()
                    if current is None:
                        # The binding this number made is gone or switched off
                        # (its token moved to another installation, or Firebase
                        # refused it): the app registers again, numbered after
                        # this one, instead of reading this number as live.
                        raise PushBindingSuperseded(binding_sequence)
                    return current
                rows = list(
                    PushDevice.objects.select_for_update()
                    .filter(
                        Q(installation_id=installation_id)
                        | Q(token_fingerprint=fingerprint)
                    )
                    .order_by("id")
                )
                by_installation = next(
                    (row for row in rows if row.installation_id == installation_id),
                    None,
                )
                by_token = next(
                    (row for row in rows if row.token_fingerprint == fingerprint),
                    None,
                )
                device = by_installation or by_token
                if device is None:
                    device = PushDevice(installation_id=installation_id)
                if by_installation is not None and by_token not in (
                    None,
                    by_installation,
                ):
                    by_token.delete()

                rotated_or_rebound = device.pk is not None and (
                    device.token_fingerprint != fingerprint or device.user_id != user.pk
                )
                device.user = user
                device.provider = PushDevice.Provider.FCM
                device.platform = platform
                device.installation_id = installation_id
                device.token = token
                device.token_fingerprint = fingerprint
                device.app_version = app_version
                device.session = session
                device.binding_sequence = binding_sequence
                device.active = True
                device.last_seen_at = timezone.now()
                if rotated_or_rebound:
                    device.last_success_at = None
                    device.last_failure_at = None
                device.save()
                return device
        except IntegrityError:
            if attempt:
                raise
    raise RuntimeError("Push device registration retry was exhausted.")


def _switch_off(devices) -> int:
    now = timezone.now()
    return devices.filter(active=True).update(
        active=False, last_seen_at=now, updated_at=now
    )


def deactivate_session_push_devices(session) -> int:
    """Switch off every device the sign-in ``session`` registered.

    Called by `apps.accounts.sessions.end_session` under the account lock, in
    the transaction that ends the sign-in. The installation's order is left
    alone: a registration of the ended sign-in is refused because the sign-in
    ended, and another sign-in's binding on the same phone stays on.
    """

    return _switch_off(PushDevice.objects.filter(session=session))


def unregister_push_device(
    *,
    user,
    installation_id: UUID,
    session_id,
    binding_sequence: int | None = None,
) -> bool:
    """Switch off this installation's device if ``session_id`` registered it.

    Owner-scoped and idempotent, and the sign-in itself stays live: this is the
    phone turning its own push off. A device another sign-in registered since
    is left alone, and an ended sign-in changes nothing, not even the
    installation's order. With ``binding_sequence`` the operation takes its
    place in that order: one numbered below an operation already applied
    raises :class:`PushBindingSuperseded` and leaves the newer registration
    on. (A sign-out is different: it ends the sign-in, so it switches its
    devices off however late it arrives; see `deactivate_session_push_devices`.)
    """

    with transaction.atomic():
        lock_account(user)
        session = SignInSession.live(user_id=user.pk, session_id=session_id)
        if session is None:
            return False
        if binding_sequence is not None:
            _claim_binding_sequence(
                installation_id,
                binding_sequence,
                operation=Operation.UNREGISTER,
                user_id=user.pk,
                session_id=session.pk,
            )
        return bool(
            _switch_off(
                PushDevice.objects.filter(
                    user=user, installation_id=installation_id, session=session
                )
            )
        )


def deactivate_all_push_devices(*, user) -> int:
    """Switch off every active installation of ``user`` (L18A, ending sessions).

    Used when the account changes hands: a device left on would keep delivering
    the owner's notifications to a phone that is no longer theirs. The caller
    ends every sign-in in the same transaction, so no token issued before can
    register a phone again; the app registers on its next sign-in.
    """

    return _switch_off(PushDevice.objects.filter(user=user))


def _preference_allows(
    user_id: int, category: str, preferences: dict[int, NotificationPreference]
) -> bool:
    preference = preferences.get(user_id)
    if category == "messages":
        return preference is None or preference.messages_enabled
    if category == "marketplace":
        return preference is None or preference.marketplace_enabled
    return True


def _safe_data(
    *, channel: str, event_id: str, notification_id: int | None, payload: dict[str, Any]
) -> dict[str, str]:
    data = {"channel": channel, "event_id": event_id}
    if notification_id is not None:
        data["notification_id"] = str(notification_id)
    for key in _SAFE_DATA_FIELDS:
        value = payload.get(key)
        if value is not None and key != "notification_id":
            rendered = str(value)
            if len(rendered) <= 128:
                data[key] = rendered
    return data


def enqueue_fcm_for_event(
    *,
    channel: str,
    event_id: str,
    payload: dict[str, Any],
    targets: list[int],
) -> int:
    """XADD localized per-user multicast payloads; return entry count."""

    if not bool(getattr(settings, "FCM_ENABLED", False)):
        return 0
    spec = _PUSH_SPECS.get(channel)
    if spec is None or not targets:
        return 0

    devices = list(
        PushDevice.objects.filter(user_id__in=targets, active=True)
        .select_related("user")
        .order_by("user_id", "id")
    )
    if not devices:
        return 0
    preferences = {
        row.user_id: row
        for row in NotificationPreference.objects.filter(user_id__in=targets)
    }
    notification_ids = dict(
        Notification.objects.filter(
            event_id=event_id, recipient_id__in=targets
        ).values_list("recipient_id", "id")
    )
    by_user: dict[int, list[PushDevice]] = defaultdict(list)
    for device in devices:
        by_user[device.user_id].append(device)

    category, android_channel = spec
    collapse_key = _collapse_key(channel, payload)
    progress_kind = str(payload.get("progress_kind", "")).strip().lower()
    mode = str(payload.get("mode", "")).strip().upper()
    readers = [
        user_id for user_id in by_user if _preference_allows(user_id, category, preferences)
    ]
    languages = {
        user_id: normalize_communication_language(
            by_user[user_id][0].user.preferred_language
        )
        for user_id in readers
    }
    notices = wording.write(
        [wording.Event(user_id, channel, payload, languages[user_id]) for user_id in readers],
        lock_screen=True,
    )
    pending_entries: list[dict[str, str]] = []
    for user_id, notice in zip(readers, notices, strict=True):
        user_devices = by_user[user_id]
        language = languages[user_id]
        title, body = notice.title, notice.body
        notification_id = notification_ids.get(user_id)
        data = _safe_data(
            channel=channel,
            event_id=event_id,
            notification_id=notification_id,
            payload=payload,
        )
        if (
            channel == channels.JOURNEY_LEG_REMINDER
            and notification_id is not None
            # Only a step the app draws with buttons carries a tag: the app
            # replaces the system-drawn notification with its own buttoned one.
            and (progress_kind, mode) in _BUTTONED_REMINDERS
        ):
            # One stream entry per phone: each carries its own signed answer
            # token, which names that notification and that device. The token
            # exists only here, never in the stored inbox payload.
            from apps.trips.reminder_answers import mint_answer_token

            android_tag = f"wassla.reminder.{notification_id}"
            batches = [
                (
                    [device],
                    {
                        **data,
                        "answer_token": mint_answer_token(
                            notification_id=notification_id, device_id=device.pk
                        ),
                        "title": title,
                        "body": body,
                        "language": language,
                        "notification_tag": android_tag,
                    },
                )
                for device in user_devices
            ]
            # iOS registers one action-button set per category, so the entry
            # names the one this reminder's mode and step use.
            apns_category = f"wassla.reminder.{mode}.{progress_kind}"
        else:
            batches = [
                (user_devices[offset : offset + _FCM_MAX_TOKENS], data)
                for offset in range(0, len(user_devices), _FCM_MAX_TOKENS)
            ]
            android_tag = None
            apns_category = None
        for batch, batch_data in batches:
            fcm_payload = {
                "event_id": event_id,
                "user_id": user_id,
                "tokens": [device.token for device in batch],
                "device_ids": [device.pk for device in batch],
                "token_fingerprints": [
                    device.token_fingerprint for device in batch
                ],
                # The worker sends to a device only while the sign-in that
                # registered it is still the one bound to it (N1, N-F).
                "session_ids": [str(device.session_id) for device in batch],
                "title": title,
                "body": body,
                "android_channel_id": android_channel,
                "collapse_key": collapse_key,
                "data": batch_data,
                **({"android_tag": android_tag} if android_tag else {}),
                **({"apns_category": apns_category} if apns_category else {}),
            }
            pending_entries.append(
                {
                    "event_id": event_id,
                    "user_id": str(user_id),
                    "payload": json.dumps(fcm_payload, separators=(",", ":")),
                }
            )
    if not pending_entries:
        return 0

    from apps.core.redis_bus import get_client

    # One network round trip for a fanout. Notification rows remain the durable
    # per-recipient audit; batching changes only transport enqueue mechanics.
    pipeline = get_client().pipeline(transaction=False)
    for fields in pending_entries:
        pipeline.xadd(
            settings.FCM_STREAM,
            fields,
            maxlen=_STREAM_MAXLEN,
            approximate=True,
        )
    pipeline.execute()
    return len(pending_entries)


def consume_fcm_results(*, limit: int = 100) -> int:
    """Apply Go sender feedback without ever moving raw tokens across logs."""

    if limit <= 0 or limit > 500:
        raise ValueError("FCM feedback limit must be between 1 and 500.")
    if not bool(getattr(settings, "FCM_ENABLED", False)):
        return 0
    client = None
    try:
        from apps.core.redis_bus import get_client

        client = get_client()
        try:
            client.xgroup_create(
                settings.FCM_RESULTS_STREAM,
                settings.FCM_RESULTS_CONSUMER_GROUP,
                id="0",
                mkstream=True,
            )
        except redis.ResponseError as exc:
            if "BUSYGROUP" not in str(exc):
                raise
        # Drain this stable consumer's pending entries before reading new ones.
        # If Django stopped after applying a result but before XACK, replay is
        # harmless because both timestamp updates are idempotent.
        messages = client.xreadgroup(
            settings.FCM_RESULTS_CONSUMER_GROUP,
            settings.FCM_RESULTS_CONSUMER_NAME,
            {settings.FCM_RESULTS_STREAM: "0"},
            count=limit,
            block=None,
        )
        if not any(entries for _stream, entries in messages):
            messages = client.xreadgroup(
                settings.FCM_RESULTS_CONSUMER_GROUP,
                settings.FCM_RESULTS_CONSUMER_NAME,
                {settings.FCM_RESULTS_STREAM: ">"},
                count=limit,
                block=None,
            )
    except redis.RedisError:
        logger.warning("push feedback stream unavailable")
        return 0

    processed = 0
    for _stream, entries in messages:
        for entry_id, fields in entries:
            try:
                raw = fields.get("payload", "")
                result = json.loads(raw)
                successful = _validated_device_results(result, "successful")
                invalid = _validated_device_results(result, "invalid")
                now = timezone.now()
                with transaction.atomic():
                    if successful:
                        PushDevice.objects.filter(
                            _device_result_query(successful), active=True
                        ).update(
                            last_success_at=now,
                            last_failure_at=None,
                            updated_at=now,
                        )
                    if invalid:
                        PushDevice.objects.filter(
                            _device_result_query(invalid)
                        ).update(
                            active=False,
                            last_failure_at=now,
                            updated_at=now,
                        )
                client.xack(
                    settings.FCM_RESULTS_STREAM,
                    settings.FCM_RESULTS_CONSUMER_GROUP,
                    entry_id,
                )
                processed += 1
            except (TypeError, ValueError, json.JSONDecodeError):
                logger.warning("dropping malformed push feedback entry id=%s", entry_id)
                client.xack(
                    settings.FCM_RESULTS_STREAM,
                    settings.FCM_RESULTS_CONSUMER_GROUP,
                    entry_id,
                )
            except Exception:
                logger.exception("push feedback application failed id=%s", entry_id)
    return processed


def _validated_device_ids(value: Any) -> list[int]:
    if value is None:
        return []
    if not isinstance(value, list) or len(value) > _FCM_MAX_TOKENS:
        raise ValueError("invalid device id list")
    ids = []
    for item in value:
        if isinstance(item, bool):
            raise ValueError("invalid device id")
        device_id = int(item)
        if device_id <= 0:
            raise ValueError("invalid device id")
        ids.append(device_id)
    return ids


def _validated_device_results(
    result: dict[str, Any], outcome: str
) -> list[tuple[int, str]]:
    ids = _validated_device_ids(result.get(f"{outcome}_device_ids"))
    fingerprints = result.get(f"{outcome}_token_fingerprints")
    if not ids and fingerprints is None:
        return []
    if not isinstance(fingerprints, list) or len(fingerprints) != len(ids):
        raise ValueError("device feedback fingerprints must align with ids")
    validated = []
    for fingerprint in fingerprints:
        if not isinstance(fingerprint, str) or len(fingerprint) != 64:
            raise ValueError("invalid token fingerprint")
        normalized = fingerprint.lower()
        if any(character not in "0123456789abcdef" for character in normalized):
            raise ValueError("invalid token fingerprint")
        validated.append(normalized)
    return list(zip(ids, validated, strict=True))


def _device_result_query(devices: list[tuple[int, str]]) -> Q:
    query = Q()
    for device_id, fingerprint in devices:
        query |= Q(id=device_id, token_fingerprint=fingerprint)
    return query


def deactivate_stale_push_devices(*, days: int = 180) -> int:
    """Disable installations not seen for a bounded operator-selected age."""

    if days < 30:
        raise ValueError("Stale-device threshold must be at least 30 days.")
    cutoff = timezone.now() - timedelta(days=days)
    return PushDevice.objects.filter(active=True, last_seen_at__lt=cutoff).update(
        active=False,
        updated_at=timezone.now(),
    )
