"""What every conversation endpoint shares: paging by message id, and photos.

Used by the sender and traveler's chat and by Wassla Support. Who may read or
write, and what a refusal says, stays with each view.
"""

from __future__ import annotations

import re

from rest_framework import status as http
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from apps.core.stored_photos import (
    PhotoInvalid,
    PhotoRefused,
    PhotoUploadHandler,
    ReceivedPhoto,
    received,
)


class ConversationView(APIView):
    #: The throttles of a text message and of one that carries a photo.
    text_scope: str
    photo_scope = "chat_photo"

    _photo: ReceivedPhoto | None = None
    _photo_error: PhotoInvalid | None = None

    def check_throttles(self, request: Request) -> None:
        if request.method != "POST":
            super().check_throttles(request)
            return
        scope = self.text_scope
        if (request.content_type or "").lower().startswith("multipart/form-data"):
            request.upload_handlers = [PhotoUploadHandler(request)]
            try:
                self._photo = received(request.FILES)
            except PhotoRefused:
                self._photo_error = PhotoInvalid("Photo exceeds 10 MiB.")
            except PhotoInvalid as exc:
                self._photo_error = exc
            if self._photo is not None or self._photo_error is not None:
                scope = self.photo_scope
        self.throttle_scope = scope
        throttle = ScopedRateThrottle()
        if not throttle.allow_request(request, self):
            self.throttled(request, throttle.wait())

    def received_photo(self) -> ReceivedPhoto | None:
        """The photo that came with this request. Raises `PhotoInvalid`; ask for it
        only once the caller may write here."""

        if self._photo_error is not None:
            raise self._photo_error
        return self._photo

    def page(self, request: Request, queryset, serialize) -> Response:
        """One page of ``queryset``, oldest first; without a cursor, the latest.

        Cursor reads deliberately avoid a generated next URL: the client
        carries the immutable message ID itself and can reconnect without
        depending on the request's query-string ordering.
        """

        cursor, page_size, error = self._read_options(request)
        if error is not None:
            return error
        name, message_id = cursor
        if name == "after_id":
            rows = list(queryset.filter(id__gt=message_id).order_by("id")[: page_size + 1])
            messages = rows[:page_size]
        else:
            if name == "before_id":
                queryset = queryset.filter(id__lt=message_id)
            rows = list(queryset.order_by("-id")[: page_size + 1])
            messages = rows[:page_size][::-1]
        return Response(
            {
                "count": len(messages),
                "results": serialize(messages),
                "has_more": len(rows) > page_size,
                "next": None,
                "oldest_id": messages[0].id if messages else None,
                "latest_id": messages[-1].id if messages else None,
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
