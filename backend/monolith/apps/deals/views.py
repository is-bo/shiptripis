"""The Deal API.

Everything a party does to a Deal that is not handover, disputes, ratings or
boosts lives here: reading it, recording the recipient, pricing a cancellation
and performing one.

Two things about the cancel endpoint are worth stating plainly, because they are
the reason it looks the way it does.

**One endpoint, two policies.** `POST /api/deals/<id>/cancel` covers cancelling
before funding and cancelling after it. They are genuinely different operations
-- one releases a reservation, the other releases a reservation *and* settles
money -- but from the client's side they are one button whose consequences the
server explains. Splitting them into two URLs would make the client decide which
policy applies, and the client is exactly the party that must not be deciding.

**The quote is separate from the act.** `GET /api/deals/<id>/cancellation`
prices a cancellation without performing one, so the confirmation screen can
show a real number, computed server-side from the Deal's frozen policy, before
anybody commits to it.
"""

from __future__ import annotations

import logging

from django.db.models import Exists, OuterRef, Prefetch, Q
from django.shortcuts import get_object_or_404
from django.utils import timezone
from rest_framework import generics, status as http
from rest_framework.exceptions import ValidationError
from rest_framework.pagination import PageNumberPagination
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.core.business_settings import NoActiveBusinessSettings
from apps.core.pagination import OnePagePaginator
from apps.core.party_money import seen_by
from apps.core.phase4_policy import InvalidPhase4Policy
from apps.core.prepared import prepared_read
from apps.discovery.profiles import current_kyc
from apps.disputes.models import Dispute
from apps.handover.services import (
    live_handover_codes_prefetch,
    pickup_differences_prefetch,
)
from apps.problems.models import ShipmentProblem
from apps.ratings.services import (
    review_window_open_q,
    with_review_deadline,
    with_viewer_rated_flags,
)

from .activity import ACTIVE, ACTIVITY_STATES, activity_q
from .cancellation import CancellationError, cancel_funded_deal, quote_cancellation
from .lifecycle import DealLifecycleError, PRE_PICKUP_STATUSES
from .models import Deal, DealLegAllocation
from .recipient import RecipientError, set_recipient
from .serializers import (
    DealRecipientWriteSerializer,
    DealSerializer,
    DealSummarySerializer,
)
from .services import DealCancellationError, cancel_pending_deal

logger = logging.getLogger(__name__)


def _deal_error_response(exc: Exception) -> Response:
    """Map a Deal-domain failure to its machine code and HTTP status.

    Every branch is explicit and an unrecognised exception becomes a generic
    `internal_error` with its message suppressed, so a stack detail can never
    reach a client through this path.
    """

    from apps.finance.settlement import SettlementError

    if isinstance(exc, RecipientError) and exc.code == "not_authorized":
        status_code = http.HTTP_403_FORBIDDEN
    elif isinstance(
        exc, (RecipientError, CancellationError, DealLifecycleError)
    ):
        status_code = http.HTTP_409_CONFLICT
    elif isinstance(exc, SettlementError):
        status_code = http.HTTP_409_CONFLICT
    elif isinstance(exc, (InvalidPhase4Policy, NoActiveBusinessSettings)):
        status_code = http.HTTP_503_SERVICE_UNAVAILABLE
    else:
        logger.error("Unmapped deal failure", exc_info=True)
        return Response(
            {"code": "internal_error", "detail": "The request could not be completed."},
            status=http.HTTP_500_INTERNAL_SERVER_ERROR,
        )
    payload = {"code": getattr(exc, "code", "deal_error"), "detail": str(exc)}
    details = getattr(exc, "details", None)
    if callable(details):
        payload.update(details())
    return Response(payload, status=status_code)


def _party_deals(user_id: int):
    """The list queryset. Kept to a bounded number of queries on purpose."""
    from apps.trips.schedule_changes import applied_pickup_shift

    return (
        Deal.objects.filter(Q(sender_id=user_id) | Q(traveler_id=user_id))
        .select_related(
            "terms",
            "terms__business_settings_version",
            "journey",
            "delivery_request",
            "delivery_request__pickup_place__parent",
            "delivery_request__delivery_place__parent",
            "delivery_request__pickup_location",
            "delivery_request__delivery_location",
            "sender",
            "sender__profile_photo",
            "traveler",
            "traveler__profile_photo",
        )
        .annotate(
            applied_pickup_shift=applied_pickup_shift(),
            has_live_problem=Exists(
                ShipmentProblem.objects.filter(
                    deal_id=OuterRef("pk"),
                    status__in=ShipmentProblem.LIVE_STATUSES,
                )
            ),
            has_open_dispute=Exists(
                Dispute.objects.filter(
                    deal_id=OuterRef("pk"),
                    status__in=Dispute.ACTIVE_STATUSES,
                )
            ),
        )
        .prefetch_related(
            Prefetch(
                "leg_allocations",
                queryset=DealLegAllocation.objects.select_related("journey_leg"),
            ),
        )
    )


def _detail_deals(user_id: int):
    """The detail queryset: the list one plus everything the rich projection reads."""

    return (
        _party_deals(user_id)
        .select_related("recipient", "payout")
        .prefetch_related("events", pickup_differences_prefetch())
    )


class DealListPagination(PageNumberPagination):
    """The historic 20-row page, with an opt-in larger page for app clients."""

    django_paginator_class = OnePagePaginator
    page_size = 20
    page_size_query_param = "page_size"
    max_page_size = 100


#: `current`: every active Deal, plus delivered Deals whose review window is
#: still open -- the bounded set the app's Home and "needs you" read.
#: `history`: everything no longer active, for lazily paged history screens.
DEAL_LIST_SCOPES = ("current", "history")


def _scoped(queryset, scope: str, *, at):
    active = activity_q(ACTIVE)
    if scope == "history":
        return queryset.filter(~active)
    # The review window is the inbox's own predicate, not an activity bucket:
    # a Deal partially refunded after delivery is "cancelled" yet still
    # ratable, and a pre-column row's deadline comes from its frozen policy.
    # So `current` and `history` may overlap for such a Deal; the app reads
    # history for the History tab and `activity_state` for the Active one.
    return with_review_deadline(queryset).filter(
        active | review_window_open_q(at=at)
    )


@prepared_read
def _listed_deals(*, user_id, at, scope, statuses, activity):
    queryset = with_viewer_rated_flags(
        _party_deals(user_id).prefetch_related(
            live_handover_codes_prefetch(),
            pickup_differences_prefetch(),
            "delivery_request__media",
        )
    ).annotate(
        sender_verified=Exists(current_kyc(OuterRef("sender_id"), at=at)),
        traveler_verified=Exists(current_kyc(OuterRef("traveler_id"), at=at)),
    )
    if scope is not None:
        queryset = _scoped(queryset, scope, at=at)
    if statuses is not None:
        queryset = queryset.filter(status__in=statuses)
    if activity is not None:
        queryset = queryset.filter(activity_q(activity))
    # A primary-key tie-break: Deals created in the same instant must not
    # swap between pages, or a paging client repeats one and skips another.
    return queryset.order_by("-created_at", "-pk")


class DealListView(generics.ListAPIView):
    """The party's Deals, optionally narrowed to one activity bucket.

    `?activity=active|completed|cancelled` is the fix for delivered Deals
    lingering under active "Sending". The client asks for a bucket by name and
    the server decides which Deals are in it, using the same rule
    `activity_state` reports on every row -- so a list filtered to `active`
    and a row that says `completed` cannot both be right.

    `?status=` is retained unchanged for the screens that genuinely want one
    lifecycle status.
    """

    serializer_class = DealSummarySerializer
    permission_classes = (IsAuthenticated,)
    pagination_class = DealListPagination

    def get_serializer_context(self):
        # One instant for the whole page, so two rows on either side of a
        # deadline cannot be judged against different clocks.
        return {**super().get_serializer_context(), "now": timezone.now()}

    def get_queryset(self):
        params = self.request.query_params
        scope, activity = params.get("scope") or None, params.get("activity") or None
        if scope and scope not in DEAL_LIST_SCOPES:
            raise ValidationError(
                {
                    "scope": (
                        "Unknown Deal scope. Expected one of: "
                        + ", ".join(DEAL_LIST_SCOPES)
                        + "."
                    )
                }
            )
        if activity and activity not in ACTIVITY_STATES:
            raise ValidationError(
                {
                    "activity": (
                        "Unknown activity filter. Expected one of: "
                        + ", ".join(ACTIVITY_STATES)
                        + "."
                    )
                }
            )
        return _listed_deals(
            user_id=self.request.user.id,
            at=timezone.now(),
            scope=scope,
            statuses=[params["status"]] if params.get("status") else None,
            activity=activity,
        )


class DealDetailView(APIView):
    permission_classes = (IsAuthenticated,)

    def get(self, request: Request, pk: int) -> Response:
        deal = get_object_or_404(_detail_deals(request.user.id), pk=pk)
        return Response(DealSerializer(deal, context={"request": request}).data)


class DealRecipientView(APIView):
    """Who receives the parcel. Sender-only, funded, before pickup.

    `PUT` is idempotent in the ordinary REST sense -- the same body twice leaves
    the same recipient -- but each write bumps a revision and appends a timeline
    event, because "the recipient changed the day before pickup" is exactly the
    kind of fact a dispute needs to be able to see.
    """

    permission_classes = (IsAuthenticated,)

    def get(self, request: Request, pk: int) -> Response:
        deal = get_object_or_404(_detail_deals(request.user.id), pk=pk)
        from .recipient import recipient_projection

        projection = recipient_projection(
            deal=deal,
            recipient=getattr(deal, "recipient", None),
            viewer_id=request.user.id,
        )
        if projection is None:
            return Response(
                {"code": "recipient_not_set", "detail": "No recipient recorded yet."},
                status=http.HTTP_404_NOT_FOUND,
            )
        return Response(projection)

    def put(self, request: Request, pk: int) -> Response:
        get_object_or_404(_party_deals(request.user.id), pk=pk)
        payload = DealRecipientWriteSerializer(data=request.data)
        payload.is_valid(raise_exception=True)
        try:
            result = set_recipient(
                deal_id=pk, actor_id=request.user.id, **payload.validated_data
            )
        except (RecipientError, DealLifecycleError) as exc:
            return _deal_error_response(exc)
        deal = get_object_or_404(_detail_deals(request.user.id), pk=pk)
        return Response(
            {
                "deal": DealSerializer(deal, context={"request": request}).data,
                "created": result.created,
                "revision": result.revision,
            },
            status=http.HTTP_201_CREATED if result.created else http.HTTP_200_OK,
        )

    def post(self, request: Request, pk: int) -> Response:
        return self.put(request, pk)


class DealCancellationQuoteView(APIView):
    """Price a cancellation without performing one."""

    permission_classes = (IsAuthenticated,)

    def get(self, request: Request, pk: int) -> Response:
        get_object_or_404(_party_deals(request.user.id), pk=pk)
        try:
            quote = quote_cancellation(deal_id=pk, actor_id=request.user.id)
        except Exception as exc:  # noqa: BLE001 - mapped below, never re-raised
            if isinstance(exc, (CancellationError, DealLifecycleError)):
                return _deal_error_response(exc)
            raise
        return Response(seen_by(quote.actor_role or None, quote.as_dict()))


class DealCancelView(APIView):
    """Cancel a Deal under whichever policy its current state implies."""

    permission_classes = (IsAuthenticated,)

    def post(self, request: Request, pk: int) -> Response:
        deal = get_object_or_404(_party_deals(request.user.id), pk=pk)

        # An already-cancelled Deal answers the same way it did the first time.
        # Cancelling is the one action a client is most likely to retry after a
        # dropped response, and turning that retry into a 409 would tell the
        # user their cancellation failed when it did not.
        if deal.status in (Deal.Status.PAYMENT_REQUIRED, Deal.Status.CANCELLED):
            return self._cancel_before_funding(request, pk)
        if deal.status in PRE_PICKUP_STATUSES:
            return self._cancel_after_funding(request, pk)
        if deal.pickup_confirmed_at is not None:
            return Response(
                {
                    "code": "cancellation_not_available_after_pickup",
                    "detail": (
                        "This parcel has already been picked up. Open a dispute "
                        "instead."
                    ),
                    "deal_status": deal.status,
                },
                status=http.HTTP_409_CONFLICT,
            )
        return Response(
            {
                "code": "deal_not_cancellable",
                "detail": "This delivery can no longer be cancelled.",
                "deal_status": deal.status,
            },
            status=http.HTTP_409_CONFLICT,
        )

    def _cancel_before_funding(self, request: Request, pk: int) -> Response:
        try:
            result = cancel_pending_deal(deal_id=pk, actor_id=request.user.id)
        except DealCancellationError as exc:
            return Response(
                {"code": exc.code, "detail": str(exc)},
                status=http.HTTP_409_CONFLICT,
            )
        deal = get_object_or_404(_detail_deals(request.user.id), pk=pk)
        return Response(
            {
                "deal": DealSerializer(deal, context={"request": request}).data,
                "mode": "pre_funding",
                "released_allocations": result.released_allocations,
                "changed": result.changed,
            }
        )

    def _cancel_after_funding(self, request: Request, pk: int) -> Response:
        reason = str(request.data.get("reason", ""))[:64]
        try:
            quote = cancel_funded_deal(
                deal_id=pk, actor_id=request.user.id, reason=reason
            )
        except Exception as exc:  # noqa: BLE001 - mapped below, never re-raised
            from apps.finance.settlement import SettlementError

            if isinstance(
                exc, (CancellationError, DealLifecycleError, SettlementError)
            ):
                return _deal_error_response(exc)
            raise
        deal = get_object_or_404(_detail_deals(request.user.id), pk=pk)
        return Response(
            {
                "deal": DealSerializer(deal, context={"request": request}).data,
                "mode": "after_funding",
                "settlement": seen_by(quote.actor_role or None, quote.as_dict()),
                "changed": True,
            }
        )
