"""Matching API — the routed V1 reads and the party-side closing writes.

Routed here (see `urls.py`):
  GET  /api/matches                          — list (mine, ?role=sender|traveler, ?status=)
  GET  /api/matches/<id>                     — detail (party-only)
  POST /api/matches/<id>/cancel              — either party cancels (only while pending)
  GET  /api/matches/<id>/offers              — list offers on a match (party-only)
  GET  /api/matches/<id>/chat-eligibility    — whether chat is open on this match
  POST /api/offers/<id>/decline              — counterparty declines
  POST /api/offers/<id>/withdraw             — proposer withdraws their own offer

Every V1 *negotiation write* lives in `v1_views.py` and `v1_services.py`
instead: `SenderProposeV1View`, `OfferAcceptV1View` and `OfferConfirmTotalView`.
L1A deleted the pre-V1 traveler-first write classes that used to sit in this
module; their paths are no longer routed.

Row locks here use `select_for_update(no_key=True)`, the canonical mode
asserted by `apps/finance/tests/test_phase8df_lock_order.py`.

State machine details in `models.py`.

CLAUDE.md G6: every state change publishes via `redis_bus.publish_after_commit`.
"""

from __future__ import annotations

from django.db import transaction
from django.db.models import Prefetch, Q
from django.http import Http404
from django.shortcuts import get_object_or_404
from django.utils import timezone
from rest_framework import status as http
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.blocks import blocks
from apps.core import channels, redis_bus
from apps.core.event_resources import match_resources
from apps.core.pagination import paginated_array_response
from apps.core.prepared import prepared_read
from apps.locations.models import attach_places
from apps.parcels.models import ParcelRequest

from .models import Match, MatchEvent, Offer
from .offer_deadlines import deadline_passed
from .offer_economics import OfferEconomicsReader
from .serializers import (
    MatchListSerializer,
    MatchSerializer,
    OfferSerializer,
)
from .services import chat_eligibility, is_party


# ---------- helpers ----------


def _is_party(match: Match, user_id: int) -> bool:
    return user_id in (match.sender_id, match.traveler_id)


def _domain_error(
    *,
    code: str,
    detail: str,
    status_code: int,
    **extra: object,
) -> Response:
    """Emit the V1 structured negotiation-failure envelope.

    Decline and withdraw share the machine-code vocabulary defined by
    `apps.matching.v1_services` (`not_authorized`, `offer_not_pending`,
    `match_not_pending`, ...) so a client switches on `code` and never parses
    an English sentence. The status split is unchanged: 403 separates
    authorization from 409 state, and 410 marks a retired contract.
    """

    payload: dict[str, object] = {"code": code, "detail": detail}
    payload.update(extra)
    return Response(payload, status=status_code)


def _offer_expired_response(offer: Offer) -> Response:
    """Spec 17.1: from the deadline on, an offer takes no answer and no withdrawal."""

    return _domain_error(
        code="offer_expired",
        detail="The response deadline of this offer has passed.",
        status_code=http.HTTP_409_CONFLICT,
        expires_at=offer.expires_at.isoformat(),
    )


@prepared_read
def _matches(*, pk, sender_id, traveler_id, statuses):
    """Delivery matches with what `MatchSerializer` reads, except their places.

    With both parties named, either one is enough.
    """

    party = Q()
    if sender_id is not None:
        party |= Q(sender_id=sender_id)
    if traveler_id is not None:
        party |= Q(traveler_id=traveler_id)
    queryset = Match.objects.filter(party)
    if pk is not None:
        queryset = queryset.filter(pk=pk)
    else:
        queryset = queryset.filter(parcel__kind=ParcelRequest.Kind.DELIVERY)
    if statuses is not None:
        queryset = queryset.filter(status__in=statuses)
    # No `.distinct()`: every join here is single-valued (forward foreign
    # keys and the one-to-one Deal) and the role union is one OR'd WHERE,
    # so a Match cannot repeat. DISTINCT over this wide select only cost
    # PostgreSQL about 65 ms of planning per page (K7 D).
    return (
        queryset.select_related(
            "parcel",
            "parcel__deliveryrequest",
            "parcel__deliveryrequest__pickup_location",
            "parcel__deliveryrequest__delivery_location",
            "sender",
            "sender__profile_photo",
            "traveler",
            "traveler__profile_photo",
            "deal",
        )
        .prefetch_related(
            "parcel__deliveryrequest__media",
            Prefetch(
                "offers",
                # An accepted offer's Boost economics are read from its Deal's
                # frozen terms (J6.1), so they are joined here rather than fetched
                # once per row.
                queryset=Offer.objects.select_related("deal__terms").order_by(
                    "-created_at"
                ),
                to_attr="_ordered_offers",
            ),
        )
        .order_by("-created_at", "-pk")
    )


def _attach_match_places(matches) -> None:
    deliveries = [
        match.parcel.deliveryrequest
        for match in matches
        if hasattr(match.parcel, "deliveryrequest")
    ]
    attach_places((deliveries, "pickup_place", "delivery_place"))


def _match_or_404(pk: int) -> Match:
    matches = _matches(pk=pk, sender_id=None, traveler_id=None, statuses=None)[:1]
    if not matches:
        raise Http404("No Match matches the given query.")
    _attach_match_places(matches)
    return matches[0]


# ---------- views ----------


class MatchListView(APIView):
    permission_classes = (IsAuthenticated,)

    def get(self, request: Request) -> Response:
        params = request.query_params
        role, user_id = params.get("role"), request.user.pk

        def serialize(matches):
            _attach_match_places(matches)
            # Batch the paid Boost rates for the page.
            economics = OfferEconomicsReader(matches)
            return MatchListSerializer(
                matches,
                many=True,
                context={"request": request, "offer_economics": economics},
            ).data

        return paginated_array_response(
            request,
            _matches(
                pk=None,
                sender_id=None if role == "traveler" else user_id,
                traveler_id=None if role == "sender" else user_id,
                statuses=[params["status"]] if params.get("status") else None,
            ),
            serialize=serialize,
        )


class MatchDetailView(APIView):
    permission_classes = (IsAuthenticated,)

    def get(self, request: Request, pk: int) -> Response:
        match = _match_or_404(pk)
        if not _is_party(match, request.user.id):
            return Response(
                {"detail": "Not a party to this match."}, status=http.HTTP_403_FORBIDDEN
            )
        return Response(MatchSerializer(match, context={"request": request}).data)


class MatchCancelView(APIView):
    """Either party cancels a Match while it's still pending."""

    permission_classes = (IsAuthenticated,)

    def post(self, request: Request, pk: int) -> Response:
        with transaction.atomic():
            match = get_object_or_404(
                Match.objects.select_for_update(no_key=True).select_related("parcel"), pk=pk
            )
            if not _is_party(match, request.user.id):
                return Response(
                    {"detail": "Not a party."}, status=http.HTTP_403_FORBIDDEN
                )
            if match.status != Match.Status.PENDING:
                return Response(
                    {"detail": f"Cannot cancel match in status '{match.status}'."},
                    status=http.HTTP_409_CONFLICT,
                )
            now = timezone.now()
            lapsed = next(
                (
                    offer
                    for offer in Offer.objects.select_for_update(no_key=True)
                    .filter(match=match, status=Offer.Status.PENDING)
                    .order_by("pk")
                    if deadline_passed(offer, at=now)
                ),
                None,
            )
            if lapsed is not None:
                return _offer_expired_response(lapsed)

            match.status = Match.Status.CANCELLED
            match.save(update_fields=["status", "updated_at"])
            # Cancel any still-pending offer.
            Offer.objects.filter(match=match, status=Offer.Status.PENDING).update(
                status=Offer.Status.WITHDRAWN,
                responded_at=now,
            )
            MatchEvent.objects.create(
                match=match,
                actor=request.user,
                kind=MatchEvent.Kind.MATCH_CANCELLED,
                payload={"by_user_id": request.user.id},
            )
            recipient = (
                match.traveler_id
                if request.user.id == match.sender_id
                else match.sender_id
            )
            redis_bus.publish_after_commit(
                channels.OFFER_UPDATED,
                {
                    **match_resources(match),
                    "status": "cancelled",
                    "recipient_id": recipient,
                },
                targets=[recipient],
                actor_id=request.user.id,
            )

        return Response(
            MatchSerializer(_match_or_404(match.pk), context={"request": request}).data
        )


class OfferListView(APIView):
    permission_classes = (IsAuthenticated,)

    def get(self, request: Request, pk: int) -> Response:
        match = get_object_or_404(
            Match.objects.select_related("parcel", "parcel__deliveryrequest"), pk=pk
        )
        if not _is_party(match, request.user.id):
            return Response({"detail": "Not a party."}, status=http.HTTP_403_FORBIDDEN)
        offers = match.offers.select_related("deal__terms")
        return Response(
            OfferSerializer(
                offers, many=True, context={"request": request, "match": match}
            ).data
        )


def decline_offer(*, offer_id: int, actor) -> tuple[Match, Offer] | Response:
    """Counterparty declines a pending offer; returns `(match, offer)` or an error Response."""

    with transaction.atomic():
        initial_offer = get_object_or_404(Offer, pk=offer_id)
        match = get_object_or_404(
            Match.objects.select_for_update(no_key=True), pk=initial_offer.match_id
        )
        offer = get_object_or_404(
            Offer.objects.select_for_update(no_key=True), pk=initial_offer.pk
        )
        if not _is_party(match, actor.id):
            return _domain_error(
                code="not_authorized",
                detail="Only a party to this match may decline its offer.",
                status_code=http.HTTP_403_FORBIDDEN,
            )
        if offer.proposer_id == actor.id:
            return _domain_error(
                code="not_authorized",
                detail="Cannot decline your own offer; withdraw instead.",
                status_code=http.HTTP_403_FORBIDDEN,
            )
        if deadline_passed(offer, at=timezone.now()):
            return _offer_expired_response(offer)
        if offer.status != Offer.Status.PENDING:
            return _domain_error(
                code="offer_not_pending",
                detail="The offer is no longer pending.",
                status_code=http.HTTP_409_CONFLICT,
                offer_status=offer.status,
            )

        offer.status = Offer.Status.DECLINED
        offer.responded_at = timezone.now()
        offer.save(update_fields=["status", "responded_at", "updated_at"])
        if offer.economics_version == Offer.EconomicsVersion.V1_EUR:
            # A declined and a withdrawn negotiation are the same
            # user-visible outcome, so both terminate the Match as
            # CANCELLED. EXPIRED is reserved for system-driven endings
            # (superseded by a competing acceptance, reservation lapse).
            # Who ended it stays recorded on the MatchEvent and the Offer.
            match.status = Match.Status.CANCELLED
            match.save(update_fields=["status", "updated_at"])
        MatchEvent.objects.create(
            match=match,
            offer=offer,
            actor=actor,
            kind=MatchEvent.Kind.OFFER_DECLINED,
            payload={},
        )
        redis_bus.publish_after_commit(
            channels.OFFER_UPDATED,
            {
                **match_resources(match),
                "offer_id": offer.id,
                "status": "declined",
                "recipient_id": offer.proposer_id,
            },
            targets=[offer.proposer_id],
            actor_id=actor.id,
        )
        return match, offer


class OfferDeclineView(APIView):
    """Counterparty declines a pending offer.

    A traveler's decline closes this parcel and journey pair for good; another
    trip or another parcel starts fresh.
    """

    permission_classes = (IsAuthenticated,)

    def post(self, request: Request, pk: int) -> Response:
        result = decline_offer(offer_id=pk, actor=request.user)
        if isinstance(result, Response):
            return result
        match, offer = result
        return Response(
            OfferSerializer(offer, context={"request": request, "match": match}).data
        )


class MatchChatEligibilityView(APIView):
    """Whether the caller may open chat for this match.

    Chat is gated on funding: the match's Deal must have ``funded_at``.
    No funding, no chat. This protects both parties (no pre-payment harassment
    funnel) and matches our user-privacy obligation -- counterparty PII flows
    only after both have committed money + acceptance.

    Returned shape is stable so the Go chat-service can call it before
    upgrading a WebSocket without parsing free-form errors:

      { "eligible": bool, "reason": str, "match_id": int, "blocked_by_me": bool, "staff_can_read": bool }

    ``blocked_by_me`` says whether the caller blocks the other party, so the
    app can offer to lift it; it is false for anyone who is not a party.
    ``staff_can_read`` is true for a party while the deal has an active
    dispute, so both parties are told that staff can read the conversation;
    it is false otherwise and for anyone who is not a party.

    Reasons (caller may surface verbatim):
      ok                    -- chat allowed
      not_a_party           -- caller is not sender/traveler on this match
      no_accepted_offer     -- match has no accepted offer yet
      payment_pending       -- accepted offer exists but its payment is not funded
      match_closed          -- match cancelled / expired
      blocked               -- one of the parties blocks the other
    """

    permission_classes = (IsAuthenticated,)

    def get(self, request: Request, pk: int) -> Response:
        match = get_object_or_404(
            Match.objects.only(
                "id",
                "sender_id",
                "traveler_id",
                "status",
                "journey_id",
            ),
            pk=pk,
        )
        # 200 with eligible=false (not 403) -- caller may be the Go chat-service
        # calling on behalf of a user; we want a uniform shape it can cache.
        eligible, reason = chat_eligibility(match, request.user.id)
        is_member = is_party(match, request.user.id)
        blocked_by_me = is_member and blocks(
            request.user.id,
            match.traveler_id if request.user.id == match.sender_id else match.sender_id,
        )
        staff_can_read = False
        if is_member:
            from apps.disputes.models import Dispute

            staff_can_read = Dispute.objects.filter(
                deal__match_id=match.id,
                status__in=Dispute.ACTIVE_STATUSES,
            ).exists()
        return Response(
            {
                "eligible": eligible,
                "reason": reason,
                "match_id": match.id,
                "blocked_by_me": blocked_by_me,
                "staff_can_read": staff_can_read,
            }
        )


class OfferWithdrawView(APIView):
    """Proposer withdraws their own pending offer."""

    permission_classes = (IsAuthenticated,)

    def post(self, request: Request, pk: int) -> Response:
        with transaction.atomic():
            initial_offer = get_object_or_404(Offer, pk=pk)
            match = get_object_or_404(
                Match.objects.select_for_update(no_key=True), pk=initial_offer.match_id
            )
            offer = get_object_or_404(
                Offer.objects.select_for_update(no_key=True).select_related("match"),
                pk=initial_offer.pk,
            )
            if offer.proposer_id != request.user.id:
                return _domain_error(
                    code="not_authorized",
                    detail="Only the proposer may withdraw this offer.",
                    status_code=http.HTTP_403_FORBIDDEN,
                )
            if deadline_passed(offer, at=timezone.now()):
                return _offer_expired_response(offer)
            if offer.status != Offer.Status.PENDING:
                return _domain_error(
                    code="offer_not_pending",
                    detail="The offer is no longer pending.",
                    status_code=http.HTTP_409_CONFLICT,
                    offer_status=offer.status,
                )
            if match.status != Match.Status.PENDING:
                return _domain_error(
                    code="match_not_pending",
                    detail="The match is no longer pending.",
                    status_code=http.HTTP_409_CONFLICT,
                    match_status=match.status,
                )

            offer.status = Offer.Status.WITHDRAWN
            offer.responded_at = timezone.now()
            offer.save(update_fields=["status", "responded_at", "updated_at"])
            if offer.economics_version == Offer.EconomicsVersion.V1_EUR:
                match.status = Match.Status.CANCELLED
                match.save(update_fields=["status", "updated_at"])
            MatchEvent.objects.create(
                match=offer.match,
                offer=offer,
                actor=request.user,
                kind=MatchEvent.Kind.OFFER_WITHDRAWN,
                payload={},
            )
            recipient = (
                offer.match.sender_id
                if request.user.id == offer.match.traveler_id
                else offer.match.traveler_id
            )
            redis_bus.publish_after_commit(
                channels.OFFER_UPDATED,
                {
                    **match_resources(match),
                    "offer_id": offer.id,
                    "status": "withdrawn",
                    "recipient_id": recipient,
                },
                targets=[recipient],
                actor_id=request.user.id,
            )

        return Response(
            OfferSerializer(offer, context={"request": request, "match": match}).data
        )
