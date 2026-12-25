"""Owner-scoped Stripe Connect setup API.

Four authenticated actions, one per thing a Traveler can actually do:

* **Continue with Stripe** — `POST .../stripe/onboarding` creates or reuses the
  account and returns one short-lived URL to our payout setup page.
* **Resume setup** — the same call after an expired link. The open link lives
  five minutes; a new one is minted by an authenticated request.
* **Refresh status** — `POST .../stripe/refresh` re-reads Stripe and
  re-evaluates readiness.
* **Manage with Stripe** — `POST .../stripe/dashboard` returns a single-use
  Express Dashboard URL so bank details are changed at Stripe, not here.
"""

from __future__ import annotations

import logging

from django.core.exceptions import ValidationError as DomainError
from rest_framework import serializers
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.throttling import UserRateThrottle
from rest_framework.views import APIView

from .payout_accounts import (
    AccountKeptProviderError,
    destination_account,
    open_dashboard,
    refresh_account,
    require_connect_enabled,
    start_onboarding,
)
from .payout_mobile import setup_gate
from .payout_profile_api import (
    PayoutSetupMember,
    StrictInput,
    method_projection,
    one_read,
    setup_refusal,
)
from .providers.base import ProviderError
from .providers.stripe_connect import get_connect_gateway
from .models import TravelerPayoutMethod

logger = logging.getLogger(__name__)


class ConnectThrottle(UserRateThrottle):
    #: Every action behind this throttle makes a live provider call, so the
    #: budget is per-user and deliberately small.
    rate = "10/min"
    scope = "payout_connect"


class OnboardingInput(StrictInput):
    #: Optional. When present it must be the saved EUR declaration's country:
    #: the call checks that the caller saw the same declaration. A country
    #: change is the preference PATCH's.
    country = serializers.CharField(
        max_length=2, required=False, default="", allow_blank=True
    )


class ConnectView(APIView):
    # As `ProfileView`: the member setup gate, a confirmed email included
    # (L18A), before the body is read.
    permission_classes = [IsAuthenticated, PayoutSetupMember]
    throttle_classes = [ConnectThrottle]

    def finalize_response(self, request, response, *args, **kwargs):
        response = super().finalize_response(request, response, *args, **kwargs)
        response["Cache-Control"] = "no-store, private"
        return response

    def _method(self, request):
        method = TravelerPayoutMethod.objects.filter(
            traveler=request.user, method="stripe_connect"
        ).first()
        if not method:
            raise DomainError("Enable the EUR payout preference first.")
        return method

    def _account(self, request):
        """The Traveler's own account, resolved from their own method row.

        Ownership is derived server-side from the authenticated user every
        time. There is no request field naming an account, so there is nothing
        for one Traveler to point at another's setup with. An account from
        another platform or mode is refused here, as the read stops offering
        it, before any Stripe call.
        """

        return destination_account(request.user)

    def handle_exception(self, exc):
        refusal = setup_refusal(exc, self.request.user)
        if refusal is not None:
            return refusal
        if isinstance(exc, ProviderError):
            # Provider prose never reaches the client; a stable machine code
            # does. A failed read or creation leaves the stored readiness as it
            # was. A failure after the account was bound keeps that account,
            # and the next call reuses it; the client refetches either way.
            logger.warning("finance.connect_provider_error code=%s", exc.code)
            return Response(
                {
                    "code": "stripe_connect_provider_error",
                    "detail": "Stripe did not finish this step after your payout account was saved. Try again."
                    if isinstance(exc, AccountKeptProviderError)
                    else "Stripe could not be reached. Try again.",
                },
                status=502,
            )
        if isinstance(exc, DomainError):
            return Response(
                {
                    "code": getattr(exc, "code", "") or "payout_setup_invalid",
                    "detail": "Payout setup validation failed.",
                },
                status=400,
            )
        return super().handle_exception(exc)


class StripeOnboardingView(ConnectView):
    """Start or resume payout setup on our embedded setup page."""

    def post(self, request):
        data = OnboardingInput(data=request.data)
        data.is_valid(raise_exception=True)
        require_connect_enabled()
        result = start_onboarding(
            actor=request.user, country=data.validated_data["country"].upper()
        )
        return Response(
            {
                # The only place this URL ever appears. Not persisted, not
                # audited, not logged, not pushed.
                "onboarding_url": result["url"],
                "expires_at": result["expires_at"],
                # The method as the link was checked against it, read in the
                # same transaction.
                "method": result["method"],
            },
            status=201,
        )


class StripeReadinessRefreshView(ConnectView):
    """Re-read authoritative account state from Stripe."""

    def post(self, request):
        data = StrictInput(data=request.data)
        data.is_valid(raise_exception=True)
        require_connect_enabled()
        _, account = self._account(request)
        refresh_account(account, gateway=get_connect_gateway())
        with one_read():
            body = {"method": method_projection(self._method(request), setup_gate(request.user))}
        return Response(body)


class StripeDashboardView(ConnectView):
    """Single-use Express Dashboard access for the account's own owner."""

    def post(self, request):
        data = StrictInput(data=request.data)
        data.is_valid(raise_exception=True)
        url = open_dashboard(actor=request.user)
        return Response({"dashboard_url": url}, status=201)
