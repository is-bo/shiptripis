"""Chat write + history endpoints (payment-gated 1:1 on a Match).

Django owns persistence. On send we:
  1. gate on `matching.services.chat_eligibility` (payment-gated — the same
     rule the pre-flight `chat-eligibility` endpoint returns);
  2. persist a `ChatMessage`;
  3. publish `chat.message.new` after commit with `targets=[other_member]`.

The Go chat-service subscribes to `chat.message.new` and fans the raw payload
to the recipient's live WebSocket. It never writes `chat_message` itself.
"""

from __future__ import annotations

from django.db import transaction
from django.db.models import Count, Exists, OuterRef, Q, Subquery
from django.shortcuts import get_object_or_404
from django.utils import timezone
from rest_framework import status as http
from rest_framework.pagination import PageNumberPagination
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.blocks import block, unblock
from apps.accounts.models import UserBlock
from apps.core import channels, redis_bus
from apps.core.pagination import OnePagePaginator
from apps.core.stored_photos import PhotoInvalid, PhotoStorageUnavailable, stored
from apps.locations.models import attach_served_mappings
from apps.matching.find_travelers import first_name
from apps.matching.models import Match
from apps.matching.services import (
    REASON_BLOCKED,
    REASON_NOT_A_PARTY,
    REASON_OK,
    chat_eligibility,
    chat_history_visible,
    is_party,
)

from .conversation_view import ConversationView
from .models import CHAT_PHOTO_PREFIX, ChatMessage
from .moderation import ChatModerationError, file_report
from .serializers import (
    ChatMessageSerializer,
    ChatReportSerializer,
    ChatSendSerializer,
    ChatThreadSerializer,
)


class _Pagination(PageNumberPagination):
    django_paginator_class = OnePagePaginator
    page_size = 50
    page_size_query_param = "page_size"
    max_page_size = 200


class ChatMessagesView(ConversationView):
    """GET  /api/matches/<id>/chat/messages — thread history, oldest first.
    POST /api/matches/<id>/chat/messages — send a message, a photo or both.
    """

    permission_classes = (IsAuthenticated,)
    text_scope = "chat_message"

    def get_queryset(self):
        match = get_object_or_404(
            Match.objects.only(
                "id",
                "sender_id",
                "traveler_id",
                "status",
                "journey_id",
            ),
            pk=self.kwargs["pk"],
        )
        if not is_party(match, self.request.user.id):
            # DRF turns this into a 403; parties only.
            from rest_framework.exceptions import PermissionDenied

            raise PermissionDenied("Not a party to this match.")

        # Reading is broader than sending: a closed or disputed delivery is
        # exactly when a party needs to re-read what was agreed. Sending stays
        # gated by `chat_eligibility` in `post`.
        visible, reason = chat_history_visible(match, self.request.user.id)
        if not visible:
            from rest_framework.exceptions import PermissionDenied

            raise PermissionDenied(reason)
        return (
            ChatMessage.objects.filter(match_id=match.id)
            .select_related("sender")
            # Message IDs are the immutable, unique ordering key.  Timestamp
            # ordering is not sufficient for cursor pagination when two rows
            # share the same timestamp.
            .order_by("id")
        )

    def get(self, request: Request, pk: int) -> Response:
        # Resolve the same party/funding/history gate before interpreting
        # pagination parameters, so malformed reads cannot bypass or change
        # the endpoint's existing authorization behavior.
        queryset = self.get_queryset()

        def serialize(messages):
            data = ChatMessageSerializer(messages, many=True).data
            self._mark_fetched_read(request, [row["id"] for row in data])
            return data

        return self.page(request, queryset, serialize)

    def _mark_fetched_read(self, request, ids):
        """Acknowledge only returned counterparty rows, never a whole thread."""
        if not ids:
            return
        ChatMessage.objects.filter(
            match_id=self.kwargs["pk"], id__in=ids, read_at__isnull=True
        ).exclude(sender_id=request.user.id).update(read_at=timezone.now())

    @staticmethod
    def _refused(match_id: int, reason: str) -> Response:
        # not_a_party and blocked are authorization failures (403); every
        # other reason is "the deal isn't ready for chat yet" (402
        # payment-required, with the stable reason code so the client can
        # render the right copy).
        code = (
            http.HTTP_403_FORBIDDEN
            if reason in (REASON_NOT_A_PARTY, REASON_BLOCKED)
            else http.HTTP_402_PAYMENT_REQUIRED
        )
        return Response({"reason": reason, "match_id": match_id}, status=code)

    @staticmethod
    def _photo_refused(code: str, detail: str, status: int = 400) -> Response:
        return Response({"code": code, "detail": detail}, status=status)

    def post(self, request: Request, pk: int) -> Response:
        matches = Match.objects.only("id", "sender_id", "traveler_id", "status", "journey_id")
        match = get_object_or_404(matches, pk=pk)
        eligible, reason = chat_eligibility(match, request.user.id)
        if not eligible:
            return self._refused(match.id, reason)
        try:
            photo = self.received_photo()
        except PhotoInvalid as exc:
            return self._photo_refused("chat_photo_invalid", str(exc))
        if photo is not None and not request.data.get("client_message_id"):
            return self._photo_refused(
                "chat_photo_needs_client_id",
                "client_message_id is required when sending a photo.",
            )
        s = ChatSendSerializer(data=request.data, context={"has_photo": photo is not None})
        s.is_valid(raise_exception=True)
        body = s.validated_data["body"]
        client_id = s.validated_data.get("client_message_id")
        if photo is not None and (answer := self._replayed(match, client_id, body, photo)):
            return answer
        try:
            with stored(CHAT_PHOTO_PREFIX, photo) as kept, transaction.atomic():
                return self._create(matches, pk, body=body, client_id=client_id, photo=photo, kept=kept)
        except PhotoInvalid as exc:
            return self._photo_refused("chat_photo_invalid", str(exc))
        except PhotoStorageUnavailable as exc:
            return self._photo_refused("chat_photo_storage_unavailable", str(exc), 503)

    def _replayed(self, match, client_id, body: str, photo) -> Response | None:
        """The answer to a message already sent under this id, or None."""

        if not client_id:
            return None
        previous = ChatMessage.objects.filter(
            match=match, sender=self.request.user, client_message_id=client_id
        ).first()
        if previous is None:
            return None
        if (previous.body, previous.photo_sha256) != (body, photo.sha256 if photo else ""):
            return Response({"code": "chat_idempotency_conflict"}, status=409)
        return Response(ChatMessageSerializer(previous).data, status=200)

    def _create(self, matches, pk: int, *, body: str, client_id, photo, kept) -> Response:
        # Serialize sends for this thread before allocating a message ID.
        # Otherwise ID N+1 could commit before N and an after_id cursor would
        # permanently miss N. The same lock serializes eligibility against
        # closing the Match; no financial or lifecycle rule is duplicated here.
        user = self.request.user
        match = get_object_or_404(
            matches.select_for_update(no_key=True, of=("self",)), pk=pk
        )
        eligible, reason = chat_eligibility(match, user.id)
        if not eligible:
            return self._refused(match.id, reason)
        if answer := self._replayed(match, client_id, body, photo):
            return answer
        msg = ChatMessage.objects.create(
            match=match,
            sender=user,
            body=body,
            client_message_id=client_id,
            **(kept.fields() if kept else {}),
        )
        redis_bus.publish_after_commit(
            channels.CHAT_MESSAGE_NEW,
            {
                "message_id": msg.id,
                "match_id": match.id,
                "sender_id": user.id,
                "body": msg.body,
                "has_photo": kept is not None,
                "created_at": msg.created_at.isoformat(),
                "client_message_id": str(client_id) if client_id else None,
            },
            targets=[_other_party_id(match, user.id), user.id],
            actor_id=user.id,
        )
        return Response(ChatMessageSerializer(msg).data, status=http.HTTP_201_CREATED)


class ChatThreadsView(APIView):
    """GET /api/chat/threads — the viewer's Mailroom inbox.

    Returns every match the viewer may currently chat on (i.e. `chat_eligibility`
    is OK — accepted + paid, not closed), newest activity first, with the
    counterparty name, route, last-message snippet, and the viewer's unread
    count. Each row also carries the counterparty's profile photo, joined with
    the two people so a longer inbox costs no extra query. Eligibility is
    checked per-row through the same `chat_eligibility` helper the send path
    uses, so the inbox never lists a thread the user can't actually open.
    """

    permission_classes = (IsAuthenticated,)

    def get(self, request: Request) -> Response:
        uid = request.user.id

        # The id breaks a tie in time, so the text and its removed flag always
        # come from the same message.
        last_msg = ChatMessage.objects.filter(match_id=OuterRef("pk")).order_by(
            "-created_at", "-id"
        )
        matches = (
            Match.objects.filter(Q(sender_id=uid) | Q(traveler_id=uid))
            # `deal` is the V1 chat gate, so it is joined rather than looked up
            # per row — without it every inbox render costs one extra query per
            # match. The same goes for each person's photo row.
            .select_related(
                "sender",
                "traveler",
                "sender__profile_photo",
                "traveler__profile_photo",
                "sender__public_profile",
                "traveler__public_profile",
                "parcel",
                "parcel__deliveryrequest",
                "parcel__deliveryrequest__pickup_place__parent",
                "parcel__deliveryrequest__delivery_place__parent",
                "parcel__deliveryrequest__pickup_location",
                "parcel__deliveryrequest__delivery_location",
                "deal",
            )
            .annotate(
                last_body=Subquery(last_msg.values("body")[:1]),
                last_at=Subquery(last_msg.values("created_at")[:1]),
                last_removed=Subquery(last_msg.values("removed_at")[:1]),
                last_photo_key=Subquery(last_msg.values("photo_key")[:1]),
                # Read by `chat_eligibility`, so the block costs no query per row.
                parties_blocked=Exists(
                    UserBlock.objects.filter(
                        Q(blocker_id=OuterRef("sender_id"), blocked_id=OuterRef("traveler_id"))
                        | Q(blocker_id=OuterRef("traveler_id"), blocked_id=OuterRef("sender_id"))
                    )
                ),
                blocked_by_viewer=Exists(
                    UserBlock.objects.filter(blocker_id=uid).filter(
                        Q(blocked_id=OuterRef("sender_id"))
                        | Q(blocked_id=OuterRef("traveler_id"))
                    )
                ),
                unread=Count(
                    "chat_messages",
                    filter=Q(chat_messages__read_at__isnull=True)
                    & ~Q(chat_messages__sender_id=uid),
                ),
            )
        )

        # Gate each candidate through the single source of truth. A thread is
        # listed when its history is visible — which outlives the Deal — and
        # carries `can_send` so the client knows whether to render a live
        # composer or a read-only thread.
        eligible = []
        for m in matches:
            if chat_history_visible(m, uid)[0] is not True:
                continue
            m._can_send = chat_eligibility(m, uid)[1] == REASON_OK
            m._prefetched_deal = getattr(m, "deal", None)
            eligible.append(m)
        # Most recent conversation first; matches with no messages yet sort by
        # match recency (last_at is null → fall back to created_at).
        eligible.sort(
            key=lambda m: m.last_at or m.created_at, reverse=True
        )

        paginator = _Pagination()
        # Preserve the historic first-page reach while making later threads
        # addressable through the envelope shape this endpoint already uses.
        paginator.page_size = 100
        page = paginator.paginate_queryset(eligible, request, view=self)
        attach_served_mappings(
            place
            for m in page
            if (delivery := self._delivery_of(m)) is not None
            for place in (delivery.pickup_place, delivery.delivery_place)
        )
        data = ChatThreadSerializer(
            page, many=True, context={"viewer_id": uid}
        ).data
        return paginator.get_paginated_response(data)

    @staticmethod
    def _delivery_of(match):
        return getattr(match.parcel, "deliveryrequest", None)


def _readable_match(request: Request, pk: int) -> Match:
    """The match, when the caller is a party who may read its conversation."""

    from rest_framework.exceptions import PermissionDenied

    match = get_object_or_404(
        Match.objects.select_related("parcel", "deal"), pk=pk
    )
    visible, reason = chat_history_visible(match, request.user.id)
    if not visible:
        raise PermissionDenied(reason)
    return match


def _other_party_id(match: Match, user_id: int) -> int:
    return match.traveler_id if user_id == match.sender_id else match.sender_id


class ChatMessageReportView(APIView):
    """POST /api/chat/messages/<id>/report — report a message you received.

    Answers 201 with the report the first time and 200 with the same report
    after, so a second tap changes nothing. With `block` true the sender is
    blocked too (`apps.accounts.blocks`). The reporter is never named to the
    person reported.
    """

    permission_classes = (IsAuthenticated,)

    def post(self, request: Request, pk: int) -> Response:
        message = get_object_or_404(ChatMessage.objects.only("id", "match_id", "sender_id"), pk=pk)
        match = _readable_match(request, message.match_id)
        serializer = ChatReportSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        try:
            report, created = file_report(
                message=message,
                reporter=request.user,
                reason=serializer.validated_data["reason"],
                note=serializer.validated_data["note"],
            )
        except ChatModerationError as exc:
            return Response({"code": exc.code, "detail": str(exc)}, status=exc.status)
        if serializer.validated_data["block"]:
            block(blocker=request.user, blocked_id=_other_party_id(match, request.user.id))
        return Response(
            {"id": report.pk, "status": report.status},
            status=http.HTTP_201_CREATED if created else http.HTTP_200_OK,
        )


class MatchBlockView(APIView):
    """POST   /api/matches/<id>/block — block the other party of this match.
    DELETE /api/matches/<id>/block — lift that block.

    Both answer 204 and are idempotent. Only a party who may read the
    conversation can block from it.
    """

    permission_classes = (IsAuthenticated,)

    def post(self, request: Request, pk: int) -> Response:
        match = _readable_match(request, pk)
        block(blocker=request.user, blocked_id=_other_party_id(match, request.user.id))
        return Response(status=http.HTTP_204_NO_CONTENT)

    def delete(self, request: Request, pk: int) -> Response:
        match = _readable_match(request, pk)
        unblock(blocker=request.user, blocked_id=_other_party_id(match, request.user.id))
        return Response(status=http.HTTP_204_NO_CONTENT)


class MyBlocksView(APIView):
    """GET /api/me/blocks — the people the caller blocks, newest first."""

    permission_classes = (IsAuthenticated,)

    def get(self, request: Request) -> Response:
        rows = UserBlock.objects.filter(blocker=request.user).select_related("blocked")
        return Response(
            {
                "results": [
                    {
                        "user_id": row.blocked_id,
                        "name": first_name(row.blocked.full_name),
                        "deleted": row.blocked.deleted_at is not None,
                        "blocked_at": row.created_at.isoformat(),
                    }
                    for row in rows
                ]
            }
        )


class MyBlockView(APIView):
    """DELETE /api/me/blocks/<user_id> — lift one block. 204, idempotent."""

    permission_classes = (IsAuthenticated,)

    def delete(self, request: Request, user_id: int) -> Response:
        unblock(blocker=request.user, blocked_id=user_id)
        return Response(status=http.HTTP_204_NO_CONTENT)
