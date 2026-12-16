"""Redis pub/sub publisher with the G6 / G6b guardrails baked in.

CLAUDE.md G6 — Redis publish ALWAYS after commit:
    Use `redis_bus.publish_after_commit(...)` from views/services.
    Direct calls inside a transaction body are forbidden — they leak
    ghost events on rollback.

J1 — Targeted events persist inbox and retry obligations in the business
    transaction. Transport runs after commit, with the existing durable DB
    worker recovering failures. PublishedEvent remains the delivery audit.

The Go side (chat / notif services) consumes these channels via Redis
pub/sub and writes `SET delivered:<event_id>:<user_id> 1 EX 60` on receipt;
the notif worker then marks `PublishedEvent.delivered_at`.
"""

from __future__ import annotations

import hashlib
import json
import logging
import uuid
from typing import Any

import redis
from django.conf import settings
from django.db import transaction
from django.utils import timezone

from .models import PublishedEvent

logger = logging.getLogger(__name__)

_client: redis.Redis | None = None


def get_client() -> redis.Redis:
    """Lazy-initialized Redis client. Single connection pool process-wide."""
    global _client
    if _client is None:
        _client = redis.Redis.from_url(
            settings.REDIS_URL,
            decode_responses=True,
            socket_timeout=5,
            socket_connect_timeout=2,
            health_check_interval=30,
        )
    return _client


def _payload_hash(payload: dict[str, Any]) -> str:
    canonical = json.dumps(payload, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()


def idempotent_event_id(channel: str, key: str) -> str:
    return uuid.uuid5(uuid.NAMESPACE_URL, f"shiptrip:{channel}:{key}").hex


@transaction.atomic
def publish_after_commit(
    channel: str,
    payload: dict[str, Any],
    *,
    targets: list[int] | None = None,
    actor_id: int | None = None,
    idempotency_key: str | None = None,
) -> str:
    """Schedule a Redis publish + audit-row write to fire on commit.

    `targets` lists user ids the Go notification dispatcher should fan out to
    over WS. An omitted list intentionally targets nobody. `actor_id` names the
    user who did the action: it travels on the event and is left out of the
    inbox rows and pushes, while still receiving the live WS refresh.
    """
    if not channel or not isinstance(channel, str):
        raise ValueError("channel must be a non-empty string")
    if not isinstance(payload, dict):
        raise TypeError("payload must be a dict")

    event_id = (
        idempotent_event_id(channel, idempotency_key)
        if idempotency_key else uuid.uuid4().hex
    )
    target_ids = list(
        dict.fromkeys(int(uid) for uid in (targets or []) if int(uid) > 0)
    )
    actor = int(actor_id) if actor_id is not None else None
    enriched: dict[str, Any] = {
        "event_id": event_id,
        "ts": timezone.now().isoformat(),
        "targets": target_ids,
        **({"actor_id": actor} if actor is not None else {}),
        **payload,
    }
    serialized = json.dumps(enriched, separators=(",", ":"))
    digest = _payload_hash(enriched)

    if target_ids:
        # The inbox obligation commits with the business
        # fact, not in the crash-prone after-commit delivery callback. Existing
        # uniqueness handles replay and concurrent callers without new tables.
        from datetime import timedelta

        from apps.finance.models import ScheduledJob
        from apps.finance.services import schedule_job
        from apps.notifications.models import Notification
        from apps.notifications.transport import dispatch_promptly

        notification_target_ids = [uid for uid in target_ids if uid != actor]
        created_targets = []
        for uid in notification_target_ids:
            _, created = Notification.objects.get_or_create(
                recipient_id=uid, event_id=event_id,
                defaults={"channel": channel, "payload": enriched},
            )
            if created:
                created_targets.append(uid)
        if notification_target_ids and not created_targets:
            return event_id
        notification_key = f"notification:{event_id}"
        dispatch_payload: dict[str, Any] = {"event_id": event_id}
        if not notification_target_ids:
            # Only the actor was targeted: no inbox row and no push, but the
            # event still reaches their socket so the screen can refresh.
            if ScheduledJob.objects.filter(key=notification_key).exists():
                return event_id
            dispatch_payload = {
                "event_id": event_id,
                "channel": channel,
                "envelope": enriched,
            }
        schedule_job(
            kind="notification_dispatch",
            key=notification_key,
            run_at=timezone.now() + timedelta(seconds=30),
            payload=dispatch_payload,
        )
        transaction.on_commit(
            lambda: dispatch_promptly(
                event_id,
                None if notification_target_ids else dispatch_payload,
            )
        )
        return event_id

    def _fire() -> None:
        try:
            PublishedEvent.objects.create(
                channel=channel,
                event_id=event_id,
                payload_hash=digest,
            )
        except Exception:
            logger.exception(
                "redis_bus: failed to record PublishedEvent for %s/%s — skipping publish",
                channel,
                event_id,
            )
            return
        try:
            get_client().publish(channel, serialized)
        except redis.RedisError:
            # The audit row already exists; the daily sweep will surface
            # this as undelivered. Don't re-raise — caller's commit already
            # happened, and a request shouldn't fail because Redis is sick.
            logger.exception(
                "redis_bus: PUBLISH %s failed; PublishedEvent %s will surface in sweep",
                channel,
                event_id,
            )

    transaction.on_commit(_fire)
    return event_id


_EMAIL_STREAM = "email:send"
_EMAIL_STREAM_MAXLEN = 10_000
_EMAIL_KINDS = frozenset({"verify", "reset"})


def enqueue_email_after_commit(
    to: str,
    subject: str,
    body: str,
    *,
    kind: str,
) -> str:
    """Schedule a transactional email onto the durable `email:send` stream.

    This is the FIRST XADD in Django — the rest of redis_bus is pub/sub.
    A stream (not pub/sub) is deliberate: `publish_after_commit` is
    fire-and-forget and would silently LOSE an OTP if the Go email-service
    happened to be down. A stream persists until a consumer XACKs it.

    Django renders `subject` + `body`; the Go email-service is pure transport
    (it never templates and only uses `kind` as a log/metric label). Fires on
    commit (G6) and writes a `PublishedEvent` audit row (G6b) exactly like
    `publish_after_commit`. Returns the `event_id` (UUID4 hex).
    """
    if not to or not isinstance(to, str):
        raise ValueError("to must be a non-empty string")
    if kind not in _EMAIL_KINDS:
        raise ValueError(f"kind must be one of {sorted(_EMAIL_KINDS)}, got {kind!r}")

    event_id = uuid.uuid4().hex
    payload = {
        "event_id": event_id,
        "to": to,
        "subject": subject,
        "body": body,
        "kind": kind,
    }
    serialized = json.dumps(payload, separators=(",", ":"))
    digest = _payload_hash(payload)

    def _fire() -> None:
        try:
            PublishedEvent.objects.create(
                channel=_EMAIL_STREAM,
                event_id=event_id,
                payload_hash=digest,
            )
        except Exception:
            logger.exception(
                "redis_bus: failed to record PublishedEvent for %s/%s — skipping XADD",
                _EMAIL_STREAM,
                event_id,
            )
            return
        try:
            get_client().xadd(
                _EMAIL_STREAM,
                {"event_id": event_id, "payload": serialized},
                maxlen=_EMAIL_STREAM_MAXLEN,
                approximate=True,
            )
        except redis.RedisError:
            # Audit row already exists; the daily sweep will surface this as
            # undelivered. Don't re-raise — the caller's commit already happened
            # and a request shouldn't fail because Redis is sick.
            logger.exception(
                "redis_bus: XADD %s failed; PublishedEvent %s will surface in sweep",
                _EMAIL_STREAM,
                event_id,
            )

    transaction.on_commit(_fire)
    return event_id


def mark_delivered(event_id: str) -> bool:
    """Mark a `PublishedEvent` as delivered. Idempotent.

    Called by the Go notif worker (or a Django observer) when it sees the
    downstream `delivered:<event_id>:<user_id>` Redis key. Returns True if a row
    was updated, False if no matching row exists.
    """
    updated = (
        PublishedEvent.objects.filter(event_id=event_id, delivered_at__isnull=True)
        .update(delivered_at=timezone.now())
    )
    return updated > 0
