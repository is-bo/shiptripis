"""Every write to a support conversation (docs/SUPPORT_CHAT_PLAN.md).

The rules both sides share live here once:

* the thread row is locked for every write, so ids commit in order;
* a repeated send (same ``client_message_id``) answers the first message;
* a photo is stored before the lock and released when the write is refused;
* events, emails and audit rows hold ids and states, never what was written.

Staff authority is read fresh inside the same transaction as the write it allows.
"""

from __future__ import annotations

import uuid
from dataclasses import dataclass
from io import BytesIO

from django.contrib.auth import get_user_model
from django.core.files.uploadedfile import InMemoryUploadedFile
from django.db import transaction
from django.utils import timezone

from apps.accounts.deletion import hold_active_member
from apps.admin_panel.permissions import has_all_admin_permissions, refuse_own_subject
from apps.admin_panel.services import record_admin_action
from apps.core import channels, redis_bus, stored_photos
from apps.core.marketplace_policy import marketplace_policy
from apps.disputes.models import DisputeEvidence
from apps.disputes.services import add_evidence

from . import follow_ups, topics
from .models import SupportMessage, SupportThread

ANSWER_PERMISSION = "answer_support"
PHOTO_PREFIX = "support-photos"
MAX_BODY = SupportMessage._meta.get_field("body").max_length


class SupportError(Exception):
    """A refused write, with the stable code the app and the console word."""

    def __init__(self, code: str, detail: str, *, status: int = 400):
        super().__init__(detail)
        self.code = code
        self.status = status


@dataclass(frozen=True, slots=True)
class Draft:
    """What one side wants to send."""

    client_message_id: uuid.UUID
    body: str = ""
    photo: stored_photos.ReceivedPhoto | None = None
    button: str = ""
    deal_id: int | None = None

    def same_as(self, message: SupportMessage) -> bool:
        return (
            message.body == self.body
            and message.button == self.button
            and message.deal_id == self.deal_id
            and message.photo_sha256 == (self.photo.sha256 if self.photo else "")
        )


def _check(draft: Draft) -> None:
    if len(draft.body) > MAX_BODY:
        raise SupportError("support_message_too_long", "This message is too long.")
    if not (draft.body or draft.photo or draft.button):
        raise SupportError("support_message_empty", "Write something or add a photo.")


def _deal_for(member_id: int, deal_id: int | None):
    if deal_id is None:
        return None
    deal = topics.deals_of(member_id).filter(pk=deal_id).first()
    if deal is None:
        raise SupportError("support_delivery_unknown", "This delivery isn't theirs.", status=404)
    return deal


def _replayed(member_id: int, author_id: int, draft: Draft) -> SupportMessage | None:
    message = SupportMessage.objects.filter(
        thread__member_id=member_id,
        author_id=author_id,
        client_message_id=draft.client_message_id,
    ).first()
    if message is not None and not draft.same_as(message):
        raise SupportError(
            "support_idempotency_conflict", "This message was already sent.", status=409
        )
    return message


def _lock_thread(member_id: int, *, create: bool) -> SupportThread | None:
    """The member's thread, locked. The member's row is locked first, so account
    deletion and a first message from each side queue behind one another."""

    if not hold_active_member(member_id):
        raise SupportError("support_member_unavailable", "This account was deleted.", status=410)
    if create:
        SupportThread.objects.get_or_create(
            member_id=member_id, defaults={"last_message_at": timezone.now()}
        )
    return SupportThread.objects.select_for_update().filter(member_id=member_id).first()


def _add(thread: SupportThread, *, author_id: int, from_staff: bool, draft: Draft, kept):
    return SupportMessage.objects.create(
        thread=thread,
        author_id=author_id,
        from_staff=from_staff,
        kind=SupportMessage.Kind.BUTTON if draft.button else SupportMessage.Kind.TEXT,
        body=draft.body,
        button=draft.button,
        deal_id=draft.deal_id,
        client_message_id=draft.client_message_id,
        **(kept.fields() if kept else {}),
    )


# --- the member ---------------------------------------------------------------


def send_from_member(member, draft: Draft) -> tuple[SupportMessage, bool]:
    """Send one message to Wassla Support. Returns `(message, created)`."""

    if not marketplace_policy().support_chat_enabled:
        raise SupportError("support_chat_off", "Please write to us by email.", status=409)
    _check(draft)
    if (previous := _replayed(member.pk, member.pk, draft)) is not None:
        return previous, False
    _deal_for(member.pk, draft.deal_id)
    with stored_photos.stored(PHOTO_PREFIX, draft.photo) as kept, transaction.atomic():
        thread = _lock_thread(member.pk, create=True)
        if (previous := _replayed(member.pk, member.pk, draft)) is not None:
            return previous, False
        message = _add(
            thread, author_id=member.pk, from_staff=False, draft=draft, kept=kept
        )
        started_waiting = thread.state != SupportThread.State.WAITING_US
        if started_waiting:
            thread.state = SupportThread.State.WAITING_US
            thread.waiting_since = message.created_at
        thread.last_message_at = message.created_at
        thread.save(update_fields=("state", "waiting_since", "last_message_at"))
        if started_waiting:
            follow_ups.tell_staff(thread)
    return message, True


def decide_evidence(member, message_id: int, *, add: bool) -> SupportMessage:
    """Add the member's own photo to the open dispute, or keep it private.

    Decided once. Asking the same again answers the decision already made.
    """

    with transaction.atomic():
        message = (
            SupportMessage.objects.select_for_update(of=("self",))
            .filter(pk=message_id, thread__member_id=member.pk, from_staff=False)
            .first()
        )
        if message is None:
            raise SupportError("support_message_unknown", "No such message.", status=404)
        if message.evidence_id is not None or message.evidence_declined_at is not None:
            if add != (message.evidence_id is not None):
                raise SupportError(
                    "support_evidence_decided", "You already chose for this photo.", status=409
                )
            return message
        dispute = topics.active_dispute(message.deal_id) if message.deal_id else None
        if not message.photo_key or dispute is None:
            raise SupportError(
                "support_evidence_unavailable", "This photo can't be added now.", status=409
            )
        if add:
            body = stored_photos.read(message)
            message.evidence = add_evidence(
                dispute_id=dispute.pk,
                actor_id=member.pk,
                kind=DisputeEvidence.Kind.PHOTO,
                upload=InMemoryUploadedFile(
                    BytesIO(body), "file", "photo.jpg", "image/jpeg", len(body), None
                ),
            )
        else:
            message.evidence_declined_at = timezone.now()
        message.save(update_fields=("evidence", "evidence_declined_at"))
    return message


def mark_read(member_id: int, message_ids: list[int]) -> None:
    if not message_ids:
        return
    SupportMessage.objects.filter(
        thread__member_id=member_id, pk__in=message_ids, from_staff=True, read_at__isnull=True
    ).update(read_at=timezone.now())


def clear_message(message: SupportMessage, *, now=None) -> None:
    """Clear a message's text and photo while keeping its size for photo_expired.

    The caller holds the row lock inside a transaction.
    """

    if not message.body and not message.photo_key:
        return
    if message.photo_key:
        stored_photos.release_object(message.photo_bucket, message.photo_key)
    message.body = ""
    message.photo_bucket = ""
    message.photo_key = ""
    message.photo_sha256 = ""
    message.cleared_at = message.cleared_at or (now or timezone.now())
    message.save(
        update_fields=("body", "photo_bucket", "photo_key", "photo_sha256", "cleared_at")
    )


# --- staff --------------------------------------------------------------------


def _authorize(actor, member_id: int) -> None:
    if not has_all_admin_permissions(actor, ANSWER_PERMISSION):
        raise SupportError("permission_denied", "Your staff role can't answer.", status=403)
    refuse_own_subject(actor.pk, member_id)
    if not get_user_model().objects.filter(pk=member_id, is_staff=False).exists():
        raise SupportError("support_member_unknown", "No such member.", status=404)


def _facts(thread: SupportThread) -> dict:
    return {"state": thread.state, "assignee_id": thread.assignee_id}


def _audit(actor, action: str, thread, before: dict, reason: str, **metadata) -> None:
    record_admin_action(
        actor=actor,
        action=action,
        target=thread,
        before=before,
        after=_facts(thread),
        reason=reason,
        metadata={"member_id": thread.member_id, **metadata},
    )


def _refuse_taken(thread: SupportThread, actor) -> None:
    if thread.assignee_id not in (None, actor.pk):
        raise SupportError("support_taken", "A colleague is answering.", status=409)


def _refuse_unseen(thread: SupportThread, seen: int) -> None:
    if thread.messages.filter(from_staff=False, pk__gt=seen).exists():
        raise SupportError("support_newer_message", "The member just wrote.", status=409)


def reply(actor, member_id: int, draft: Draft, *, seen: int) -> tuple[SupportMessage, bool]:
    """Answer, or write first. ``seen`` is the last message id the page showed."""

    _authorize(actor, member_id)
    _check(draft)
    if (previous := _replayed(member_id, actor.pk, draft)) is not None:
        return previous, False
    with stored_photos.stored(PHOTO_PREFIX, draft.photo) as kept, transaction.atomic():
        _authorize(actor, member_id)
        thread = _lock_thread(member_id, create=True)
        if (previous := _replayed(member_id, actor.pk, draft)) is not None:
            return previous, False
        _refuse_unseen(thread, seen)
        _refuse_taken(thread, actor)
        deal = _deal_for(member_id, draft.deal_id)
        if draft.button and (
            deal is None
            or draft.button
            not in topics.available_buttons(topics.cards([deal], member_id)[deal.pk])
        ):
            raise SupportError(
                "support_button_unavailable", "This button no longer applies.", status=409
            )
        before = _facts(thread)
        message = _add(thread, author_id=actor.pk, from_staff=True, draft=draft, kept=kept)
        thread.state = SupportThread.State.WAITING_MEMBER
        thread.waiting_since = None
        thread.assignee = actor
        thread.last_message_at = message.created_at
        thread.save(update_fields=("state", "waiting_since", "assignee", "last_message_at"))
        _audit(
            actor,
            "support.replied",
            thread,
            before,
            "Answer a member in Wassla Support",
            message_id=message.pk,
            button=message.button,
            has_photo=bool(message.photo_key),
            deal_id=message.deal_id,
        )
        redis_bus.publish_after_commit(
            channels.SUPPORT_MESSAGE_NEW, {"message_id": message.pk}, targets=[member_id]
        )
        follow_ups.after_reply(message)
    return message, True


def take(actor, member_id: int) -> SupportThread:
    """Make the conversation the actor's own, also from a colleague."""

    with transaction.atomic():
        _authorize(actor, member_id)
        thread = _lock_thread(member_id, create=False)
        if thread is None or thread.state == SupportThread.State.SOLVED:
            raise SupportError("support_nothing_open", "Nothing is waiting here.", status=409)
        if thread.assignee_id != actor.pk:
            before = _facts(thread)
            thread.assignee = actor
            thread.save(update_fields=("assignee",))
            _audit(actor, "support.taken", thread, before, "Take a support conversation")
    return thread


def solve(actor, member_id: int, *, seen: int) -> SupportThread:
    with transaction.atomic():
        _authorize(actor, member_id)
        thread = _lock_thread(member_id, create=False)
        if thread is None:
            raise SupportError("support_nothing_open", "Nothing is waiting here.", status=409)
        if thread.state == SupportThread.State.SOLVED:
            return thread
        _refuse_unseen(thread, seen)
        _refuse_taken(thread, actor)
        before = _facts(thread)
        close(thread, author_id=actor.pk)
        _audit(actor, "support.solved", thread, before, "Mark a support conversation solved")
    return thread


def close(thread: SupportThread, *, author_id: int | None) -> None:
    """Write the "Solved" line. The caller holds the thread's lock."""

    line = SupportMessage.objects.create(
        thread=thread, author_id=author_id, from_staff=True, kind=SupportMessage.Kind.SOLVED
    )
    thread.state = SupportThread.State.SOLVED
    thread.waiting_since = None
    thread.assignee = None
    thread.last_message_at = line.created_at
    thread.save(update_fields=("state", "waiting_since", "assignee", "last_message_at"))
