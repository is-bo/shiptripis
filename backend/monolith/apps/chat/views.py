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

import hashlib
import logging
import re
from io import BytesIO

from django.db import transaction
from django.db.models import Count, Exists, OuterRef, Q, Subquery
from django.shortcuts import get_object_or_404
from django.utils import timezone
from PIL import Image
from rest_framework import status as http
from rest_framework.pagination import PageNumberPagination
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from apps.accounts.blocks import block, unblock
from apps.accounts.models import UserBlock
from apps.core import channels, redis_bus
from apps.core.storage import (
    ImageRejected,
    jpeg_without_metadata,
    make_key,
    storage_for,
)
from apps.core.stored_photos import (
    MAX_UPLOAD_BYTES,
    PHOTO_STORE,
    UPLOAD_CHECK_DELAY,
    PhotoRefused,
    PhotoUploadHandler,
    _delete_now,
    _schedule_object_check,
)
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

from .models import CHAT_PHOTO_PREFIX, ChatMessage
from .moderation import ChatModerationError, file_report
from .serializers import (
    ChatMessageSerializer,
    ChatReportSerializer,
    ChatSendSerializer,
    ChatThreadSerializer,
)

logger = logging.getLogger(__name__)


def _is_multipart(request: Request) -> bool:
    return (request.content_type or "").lower().startswith("multipart/form-data")


class _Pagination(PageNumberPagination):
    page_size = 50
    page_size_query_param = "page_size"
    max_page_size = 200


class ChatMessagesView(APIView):
    """GET  /api/matches/<id>/chat/messages — thread history, oldest first.
    POST /api/matches/<id>/chat/messages — send a message.
    """

    permission_classes = (IsAuthenticated,)

    def get_throttles(self):
        if self.request.method == "POST":
            self.throttle_scope = "chat_message"
            return [ScopedRateThrottle()]
        return super().get_throttles()

    def _apply_scope(self, request: Request, scope: str) -> None:
        self.throttle_scope = scope
        throttle = ScopedRateThrottle()
        if not throttle.allow_request(request, self):
            self.throttled(request, throttle.wait())

    def check_throttles(self, request: Request) -> None:
        self._upload_error = None
        if request.method == "POST" and _is_multipart(request):
            request.upload_handlers = [PhotoUploadHandler(request)]
            try:
                has_photo = bool(request.FILES)
            except PhotoRefused as exc:
                # Throttle oversized floods too; post() checks access first, then returns 400.
                self._upload_error = exc
                self._apply_scope(request, "chat_photo")
                return
            self._apply_scope(request, "chat_photo" if has_photo else "chat_message")
            return
        super().check_throttles(request)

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
        """Read history by message-ID keyset; without a cursor, the latest window.

        Cursor reads deliberately avoid a generated next URL: the client
        carries the immutable message ID itself and can reconnect without
        depending on the request's query-string ordering.
        """
        # Resolve the same party/funding/history gate before interpreting
        # pagination parameters, so malformed reads cannot bypass or change
        # the endpoint's existing authorization behavior.
        queryset = self.get_queryset()
        cursor, page_size, error = self._read_options(request)
        if error is not None:
            return error

        if cursor[0] == "latest":
            rows = list(queryset.order_by("-id")[: page_size + 1])
            has_more = len(rows) > page_size
            messages = list(reversed(rows[:page_size]))
        elif cursor[0] == "before_id":
            rows = list(
                queryset.filter(id__lt=cursor[1])
                .order_by("-id")[: page_size + 1]
            )
            has_more = len(rows) > page_size
            messages = list(reversed(rows[:page_size]))
        else:
            rows = list(
                queryset.filter(id__gt=cursor[1])
                .order_by("id")[: page_size + 1]
            )
            has_more = len(rows) > page_size
            messages = rows[:page_size]

        data = ChatMessageSerializer(messages, many=True).data
        ids = [row["id"] for row in data]
        self._mark_fetched_read(request, ids)
        return Response(
            {
                "count": len(data),
                "results": data,
                "has_more": has_more,
                "next": None,
                "oldest_id": ids[0] if ids else None,
                "latest_id": ids[-1] if ids else None,
            }
        )

    @staticmethod
    def _parse_nonnegative_id(value: str, *, allow_zero: bool) -> int | None:
        if not isinstance(value, str):
            return None
        if not re.fullmatch(r"[0-9]{1,19}", value):
            return None
        parsed = int(value)
        if parsed > 9_223_372_036_854_775_807 or (parsed == 0 and not allow_zero):
            return None
        return parsed

    def _read_options(self, request):
        """Return ``(cursor, page_size, error)`` for a GET history request."""
        params = request.query_params
        cursor_names = ("latest", "after_id", "before_id")
        supplied = [name for name in cursor_names if name in params]
        if len(supplied) > 1:
            return None, None, Response(
                {"detail": "latest, after_id, and before_id are mutually exclusive."},
                status=http.HTTP_400_BAD_REQUEST,
            )
        for name in ("page_size", *cursor_names):
            if len(params.getlist(name)) > 1:
                return None, None, Response(
                    {"detail": f"{name} must be supplied once."},
                    status=http.HTTP_400_BAD_REQUEST,
                )

        raw_page_size = params.get("page_size", "50")
        page_size = self._parse_nonnegative_id(raw_page_size, allow_zero=False)
        if page_size is None or page_size > 200:
            return None, None, Response(
                {"detail": "page_size must be an integer from 1 to 200."},
                status=http.HTTP_400_BAD_REQUEST,
            )

        if not supplied:
            return ("latest", None), page_size, None
        name = supplied[0]
        if name == "latest":
            if params.get("latest") != "1":
                return None, None, Response(
                    {"detail": "latest must be 1."},
                    status=http.HTTP_400_BAD_REQUEST,
                )
            return ("latest", None), page_size, None

        parsed = self._parse_nonnegative_id(
            params.get(name), allow_zero=name == "after_id"
        )
        if parsed is None:
            minimum = "0 or greater" if name == "after_id" else "greater than 0"
            return None, None, Response(
                {"detail": f"{name} must be an integer {minimum}."},
                status=http.HTTP_400_BAD_REQUEST,
            )
        return (name, parsed), page_size, None

    def _mark_fetched_read(self, request, ids):
        """Acknowledge only returned counterparty rows, never a whole thread."""
        if not ids:
            return
        ChatMessage.objects.filter(
            match_id=self.kwargs["pk"], id__in=ids, read_at__isnull=True
        ).exclude(sender_id=request.user.id).update(read_at=timezone.now())

    @staticmethod
    def _eligibility_response(match_id: int, reason: str) -> Response:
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
    def _replay_response(
        previous: ChatMessage, *, body: str, photo_sha256: str
    ) -> Response:
        if previous.body != body or previous.photo_sha256 != photo_sha256:
            return Response({"code": "chat_idempotency_conflict"}, status=409)
        return Response(ChatMessageSerializer(previous).data, status=200)

    def post(self, request: Request, pk: int) -> Response:
        match_qs = Match.objects.only(
            "id", "sender_id", "traveler_id", "status", "journey_id"
        )
        match = get_object_or_404(match_qs, pk=pk)
        eligible, reason = chat_eligibility(match, request.user.id)
        if not eligible:
            return self._eligibility_response(match.id, reason)

        if getattr(self, "_upload_error", None) is not None:
            return Response(
                {"code": "chat_photo_invalid", "detail": "Photo exceeds 10 MiB."},
                status=http.HTTP_400_BAD_REQUEST,
            )

        photo_uploads = request.FILES.getlist("photo")
        total_files = sum(len(request.FILES.getlist(name)) for name in request.FILES)
        if total_files > 1 or (total_files == 1 and len(photo_uploads) != 1):
            return Response(
                {
                    "code": "chat_photo_invalid",
                    "detail": "Send exactly one image under 'photo'.",
                },
                status=http.HTTP_400_BAD_REQUEST,
            )
        upload = photo_uploads[0] if photo_uploads else None

        if upload is not None and not request.data.get("client_message_id"):
            return Response(
                {
                    "code": "chat_photo_needs_client_id",
                    "detail": "client_message_id is required when sending a photo.",
                },
                status=http.HTTP_400_BAD_REQUEST,
            )

        s = ChatSendSerializer(
            data=request.data, context={"has_photo": upload is not None}
        )
        s.is_valid(raise_exception=True)
        body = s.validated_data["body"]
        client_id = s.validated_data.get("client_message_id")

        bucket = photo_key = photo_sha256 = ""
        photo_width = photo_height = None
        if upload is not None:
            raw_bytes = upload.read(MAX_UPLOAD_BYTES + 1)
            if len(raw_bytes) > MAX_UPLOAD_BYTES:
                return Response(
                    {"code": "chat_photo_invalid", "detail": "Photo exceeds 10 MiB."},
                    status=http.HTTP_400_BAD_REQUEST,
                )
            photo_sha256 = hashlib.sha256(raw_bytes).hexdigest()
            previous = ChatMessage.objects.filter(
                match=match, sender=request.user, client_message_id=client_id
            ).first()
            if previous is not None:
                return self._replay_response(
                    previous, body=body, photo_sha256=photo_sha256
                )
            try:
                clean_bytes = jpeg_without_metadata(raw_bytes)
                with Image.open(BytesIO(clean_bytes)) as img:
                    photo_width, photo_height = img.size
            except ImageRejected:
                return Response(
                    {
                        "code": "chat_photo_invalid",
                        "detail": "File content is not a valid image.",
                    },
                    status=http.HTTP_400_BAD_REQUEST,
                )
            store = storage_for(PHOTO_STORE)
            try:
                bucket = store.require_bucket()
            except Exception:
                logger.exception("chat photo storage is not configured")
                return Response(
                    {
                        "code": "chat_photo_storage_unavailable",
                        "detail": "Photo storage is temporarily unavailable.",
                    },
                    status=http.HTTP_503_SERVICE_UNAVAILABLE,
                )
            photo_key = make_key(CHAT_PHOTO_PREFIX, "jpg")
            _schedule_object_check(
                bucket,
                photo_key,
                purpose="upload",
                run_at=timezone.now() + UPLOAD_CHECK_DELAY,
            )
            try:
                store.put(photo_key, clean_bytes, "image/jpeg")
            except Exception:
                logger.exception("chat photo upload failed")
                return Response(
                    {
                        "code": "chat_photo_storage_unavailable",
                        "detail": "Photo storage is temporarily unavailable.",
                    },
                    status=http.HTTP_503_SERVICE_UNAVAILABLE,
                )

        # Serialize sends for this thread before allocating a message ID.
        # Otherwise ID N+1 could commit before N and an after_id cursor would
        # permanently miss N. The same lock serializes eligibility against
        # closing the Match; no financial or lifecycle rule is duplicated here.
        created = False
        try:
            with transaction.atomic():
                match = get_object_or_404(
                    match_qs.select_for_update(no_key=True, of=("self",)), pk=pk
                )
                eligible, reason = chat_eligibility(match, request.user.id)
                if not eligible:
                    return self._eligibility_response(match.id, reason)
                if client_id:
                    previous = ChatMessage.objects.filter(
                        match=match, sender=request.user, client_message_id=client_id
                    ).first()
                    if previous is not None:
                        return self._replay_response(
                            previous, body=body, photo_sha256=photo_sha256
                        )

                other_id = (
                    match.traveler_id
                    if request.user.id == match.sender_id
                    else match.sender_id
                )

                msg = ChatMessage.objects.create(
                    match=match,
                    sender=request.user,
                    body=body,
                    client_message_id=client_id,
                    photo_bucket=bucket,
                    photo_key=photo_key,
                    photo_sha256=photo_sha256,
                    photo_width=photo_width,
                    photo_height=photo_height,
                )
                redis_bus.publish_after_commit(
                    channels.CHAT_MESSAGE_NEW,
                    {
                        "message_id": msg.id,
                        "match_id": match.id,
                        "sender_id": request.user.id,
                        "body": msg.body,
                        "has_photo": bool(msg.photo_key),
                        "created_at": msg.created_at.isoformat(),
                        "client_message_id": str(client_id) if client_id else None,
                    },
                    targets=[other_id, request.user.id],
                    actor_id=request.user.id,
                )
                created = True
        finally:
            if photo_key and not created:
                _delete_now(bucket, photo_key)

        return Response(
            ChatMessageSerializer(msg).data, status=http.HTTP_201_CREATED
        )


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
