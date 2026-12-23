"""The oldest app build this server still accepts (the forced update)."""

from __future__ import annotations

from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from .business_settings import NoActiveBusinessSettings
from .marketplace_policy import InvalidMarketplacePolicy, marketplace_policy
from .throttles import PUBLIC_READ_THROTTLES


class AppVersionView(APIView):
    """`GET /api/app/version`: read by the app at launch and on return, before sign-in too."""

    permission_classes = (AllowAny,)
    throttle_classes = PUBLIC_READ_THROTTLES

    def get(self, request: Request) -> Response:
        try:
            minimum = marketplace_policy().minimum_android_build
        except (NoActiveBusinessSettings, InvalidMarketplacePolicy) as exc:
            return Response(
                {
                    "code": getattr(exc, "code", "app_version_unavailable"),
                    "detail": "The app version rule is temporarily unavailable.",
                },
                status=503,
            )
        return Response({"minimum_android_build": minimum})
