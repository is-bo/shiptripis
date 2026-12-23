"""Member API for Wassla Support (docs/SUPPORT_CHAT_PLAN.md)."""

from __future__ import annotations

from botocore.exceptions import BotoCoreError, ClientError
from django.utils import timezone
from rest_framework import status as http
from rest_framework.permissions import BasePermission, IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.chat.conversation_view import ConversationView
from apps.core.marketplace_policy import marketplace_policy
from apps.core.storage import StorageNotConfigured
from apps.core.stored_photos import PhotoInvalid, PhotoStorageUnavailable
from apps.disputes.services import DisputeError, NotAuthorized

from . import hours, services, topics
from .models import SupportMessage, SupportThread
from .serializers import (
    SupportEvidenceSerializer,
    SupportMessageSerializer,
    SupportSendSerializer,
)


class _IsMember(BasePermission):
    """Block staff even when authentication bypasses MemberJWTAuthentication."""

    message = "Staff accounts sign in to the Wassla console, not the app."
    code = "staff_account"

    def has_permission(self, request, view) -> bool:
        return bool(
            request.user
            and request.user.is_authenticated
            and not request.user.is_staff
        )


def _error(code: str, detail: str, status: int) -> Response:
    return Response({"code": code, "detail": detail}, status=status)


def _serialize_messages(
    messages: list[SupportMessage], deal_cards: dict[int, dict]
) -> list[dict]:
    active_dispute_deal_ids = {
        deal_id
        for deal_id, card in deal_cards.items()
        if card["dispute"] is not None and card["dispute"]["active"]
    }
    any_dispute_deal_ids = {
        deal_id for deal_id, card in deal_cards.items() if card["dispute"] is not None
    }
    return SupportMessageSerializer(
        messages,
        many=True,
        context={
            "active_dispute_deal_ids": active_dispute_deal_ids,
            "any_dispute_deal_ids": any_dispute_deal_ids,
        },
    ).data


def _deal_cards(
    member_id: int, messages: list[SupportMessage], now
) -> dict[int, dict]:
    deal_ids = {m.deal_id for m in messages if m.deal_id is not None}
    if not deal_ids:
        return {}
    deals = list(topics.deals_of(member_id).filter(pk__in=deal_ids))
    return topics.cards(deals, member_id, now=now)


class SupportChatView(APIView):
    """GET /api/support/chat — summary for Messages. Marks nothing read."""

    permission_classes = (IsAuthenticated, _IsMember)

    def get(self, request: Request) -> Response:
        now = timezone.now()
        member_id = request.user.pk
        thread = SupportThread.objects.filter(member_id=member_id).first()
        unread_count = 0
        last_message = None
        if thread is not None:
            unread_count = thread.messages.filter(
                from_staff=True, read_at__isnull=True
            ).count()
            last = thread.messages.order_by("-id").first()
            if last is not None:
                last_message = {
                    "body": last.body,
                    "from_staff": last.from_staff,
                    "kind": last.kind,
                    "has_photo": bool(last.photo_key),
                    "created_at": last.created_at,
                }
        recent = topics.recent_deals(member_id)
        return Response(
            {
                "enabled": marketplace_policy().support_chat_enabled,
                "state": thread.state if thread is not None else "none",
                "unread_count": unread_count,
                "last_message": last_message,
                "waiting": thread is not None
                and thread.state == SupportThread.State.WAITING_US,
                **hours.promise(
                    waiting_since=thread.waiting_since if thread is not None else None,
                    now=now,
                ),
                "deals": list(topics.cards(recent, member_id, now=now).values()),
            }
        )


class SupportMessagesView(ConversationView):
    """GET / POST /api/support/messages — history and sending."""

    permission_classes = (IsAuthenticated, _IsMember)
    text_scope = "support_message"

    def get(self, request: Request) -> Response:
        now = timezone.now()
        member_id = request.user.pk
        thread = SupportThread.objects.filter(member_id=member_id).first()
        queryset = (
            SupportMessage.objects.filter(thread_id=thread.pk).order_by("id")
            if thread is not None
            else SupportMessage.objects.none()
        )
        deal_cards: dict[int, dict] = {}

        def serialize(messages: list[SupportMessage]) -> list[dict]:
            nonlocal deal_cards
            deal_cards = _deal_cards(member_id, messages, now)
            data = _serialize_messages(messages, deal_cards)
            services.mark_read(
                member_id,
                [m.pk for m in messages if m.from_staff and m.read_at is None],
            )
            return data

        response = self.page(request, queryset, serialize)
        if response.status_code != http.HTTP_200_OK:
            return response
        response.data.update(
            {
                "state": thread.state if thread is not None else "none",
                **hours.promise(
                    waiting_since=thread.waiting_since if thread is not None else None,
                    now=now,
                ),
                "deals": deal_cards,
            }
        )
        return response

    def post(self, request: Request) -> Response:
        if not marketplace_policy().support_chat_enabled:
            return _error(
                "support_chat_off",
                "Please write to us by email.",
                http.HTTP_409_CONFLICT,
            )
        try:
            photo = self.received_photo()
        except PhotoInvalid as exc:
            return _error("support_photo_invalid", str(exc), http.HTTP_400_BAD_REQUEST)
        serializer = SupportSendSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        draft = services.Draft(
            client_message_id=serializer.validated_data["client_message_id"],
            body=serializer.validated_data["body"],
            photo=photo,
            deal_id=serializer.validated_data["deal_id"],
        )
        try:
            message, created = services.send_from_member(request.user, draft)
        except PhotoInvalid as exc:
            return _error("support_photo_invalid", str(exc), http.HTTP_400_BAD_REQUEST)
        except PhotoStorageUnavailable as exc:
            return _error(
                "support_photo_unavailable",
                str(exc),
                http.HTTP_503_SERVICE_UNAVAILABLE,
            )
        except services.SupportError as exc:
            return _error(exc.code, str(exc), exc.status)
        deal_cards = _deal_cards(request.user.pk, [message], timezone.now())
        return Response(
            _serialize_messages([message], deal_cards)[0],
            status=http.HTTP_201_CREATED if created else http.HTTP_200_OK,
        )


class SupportEvidenceView(APIView):
    """POST /api/support/messages/<id>/evidence — add or decline photo evidence."""

    permission_classes = (IsAuthenticated, _IsMember)

    def post(self, request: Request, pk: int) -> Response:
        serializer = SupportEvidenceSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        try:
            message = services.decide_evidence(
                request.user, pk, add=serializer.validated_data["add"]
            )
        except services.SupportError as exc:
            return _error(exc.code, str(exc), exc.status)
        except (PhotoStorageUnavailable, StorageNotConfigured, BotoCoreError, ClientError):
            return _error(
                "support_photo_unavailable",
                "Photo storage is temporarily unavailable.",
                http.HTTP_503_SERVICE_UNAVAILABLE,
            )
        except DisputeError as exc:
            status_code = (
                http.HTTP_403_FORBIDDEN
                if isinstance(exc, NotAuthorized)
                else getattr(exc, "status", http.HTTP_409_CONFLICT)
            )
            return _error(exc.code, str(exc), status_code)
        deal_cards = _deal_cards(request.user.pk, [message], timezone.now())
        return Response(_serialize_messages([message], deal_cards)[0])
