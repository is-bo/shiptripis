"""HTTP API for V1 disputes.

    POST /api/deals/<id>/disputes                     open a dispute
    GET  /api/deals/<id>/disputes                     disputes on one delivery
    GET  /api/disputes/<id>                           one dispute (party only)
    POST /api/disputes/<id>/evidence                  add text, a photo or a video
    GET  /api/disputes/<id>/evidence/<id>/url         signed download, 5 minutes

Object-level authorization is Deal membership: a caller who is not a party to
the Deal receives a 404 rather than a 403, so dispute and Deal ids cannot be
probed for existence. Staff have no power here at all; their dispute work runs
through the console's staff API (`apps.admin_panel`), never a member token.

Nothing here decides anything. Every rule -- who may open a dispute and when,
what an evidence file must actually be, which split reconciles -- lives in
`apps.disputes.services`, and this layer maps its refusals onto status codes.
"""

from __future__ import annotations

import logging

from botocore.exceptions import BotoCoreError, ClientError
from django.db.models import Q
from django.shortcuts import get_object_or_404
from rest_framework import status as http
from rest_framework.parsers import FormParser, MultiPartParser
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from apps.core.business_settings import NoActiveBusinessSettings
from apps.core.phase4_policy import InvalidPhase4Policy
from apps.core.storage import StorageNotConfigured
from apps.deals.cancellation import CancellationError
from apps.deals.lifecycle import DealLifecycleError
from apps.deals.models import Deal
from apps.finance.settlement import SettlementError

from .models import Dispute, DisputeEvidence
from .serializers import (
    DisputeEvidenceCreateSerializer,
    DisputeEvidenceSerializer,
    DisputeOpenSerializer,
    DisputeSerializer,
)
from .services import (
    DisputeError,
    NotAuthorized,
    add_evidence,
    evidence_download_url,
    open_dispute,
    visible_disputes_for,
)

logger = logging.getLogger(__name__)

#: The failures this API knows how to speak about. Anything else is a bug and
#: must reach DRF's own handler rather than being reshaped into a dispute
#: error -- a blanket `except Exception` here would quietly turn a serializer
#: failure or a database error into a 500 that looks like a domain refusal.
MAPPED_FAILURES = (
    DisputeError,
    SettlementError,
    CancellationError,
    DealLifecycleError,
    NoActiveBusinessSettings,
    InvalidPhase4Policy,
)


def _dispute_error_response(exc: Exception) -> Response:
    """Map a domain failure to its machine code and structured detail.

    Every branch is explicit, and an unrecognised exception becomes a generic
    `internal_error` with its message suppressed rather than echoed.
    """

    if isinstance(exc, NotAuthorized):
        status_code = http.HTTP_403_FORBIDDEN
    elif isinstance(exc, DisputeError):
        # `EvidenceDeleted` carries 410 (gone for good); every other refusal
        # in this family is a conflict with current state.
        status_code = getattr(exc, "status", http.HTTP_409_CONFLICT)
    elif isinstance(exc, (SettlementError, CancellationError, DealLifecycleError)):
        status_code = http.HTTP_409_CONFLICT
    elif isinstance(exc, (NoActiveBusinessSettings, InvalidPhase4Policy)):
        status_code = http.HTTP_503_SERVICE_UNAVAILABLE
    else:
        logger.error("Unmapped dispute failure", exc_info=True)
        return Response(
            {
                "code": "internal_error",
                "detail": "The request could not be completed.",
            },
            status=http.HTTP_500_INTERNAL_SERVER_ERROR,
        )

    payload = {"code": getattr(exc, "code", "dispute_error"), "detail": str(exc)}
    details = getattr(exc, "details", None)
    if callable(details):
        payload.update(details())
    return Response(payload, status=status_code)


def _party_deal(user_id: int, pk: int) -> Deal:
    """The Deal, if this caller is a party to it. A stranger gets a 404."""

    return get_object_or_404(
        Deal.objects.filter(Q(sender_id=user_id) | Q(traveler_id=user_id)),
        pk=pk,
    )


# --- party surface -----------------------------------------------------------


class DealDisputesView(APIView):
    """Open a dispute on a delivery, or list the ones already on it.

    Both verbs live on one view because they are one resource. A party may hold
    only one active dispute per Deal -- the database says so -- and opening a
    second time returns the first, so a client that retries a timed-out request
    gets its dispute rather than a conflict.
    """

    permission_classes = (IsAuthenticated,)

    def get(self, request: Request, pk: int) -> Response:
        _party_deal(request.user.id, pk)
        disputes = visible_disputes_for(request.user.id).filter(deal_id=pk)
        return Response(
            DisputeSerializer(
                disputes, many=True, context={"is_staff": False}
            ).data
        )

    def post(self, request: Request, pk: int) -> Response:
        _party_deal(request.user.id, pk)
        serializer = DisputeOpenSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        try:
            dispute = open_dispute(
                deal_id=pk,
                actor_id=request.user.id,
                category=serializer.validated_data["category"],
                reason_text=serializer.validated_data["reason_text"],
            )
        except MAPPED_FAILURES as exc:
            return _dispute_error_response(exc)
        return Response(
            DisputeSerializer(
                visible_disputes_for(request.user.id).get(pk=dispute.pk),
                context={"is_staff": False},
            ).data,
            status=http.HTTP_201_CREATED,
        )


class DisputeDetailView(APIView):
    """One dispute, projected for a party to its Deal.

    Anybody else is told the dispute does not exist.
    """

    permission_classes = (IsAuthenticated,)

    def get(self, request: Request, pk: int) -> Response:
        dispute = get_object_or_404(visible_disputes_for(request.user.id), pk=pk)
        return Response(
            DisputeSerializer(dispute, context={"is_staff": False}).data
        )


class DisputeEvidenceView(APIView):
    """Add one piece of evidence to a live dispute.

    Multipart, because photos and video are the point. The upload is checked
    against the administrator's policy and against its own leading bytes before
    it reaches the private bucket, and the response never names where it landed.
    """

    permission_classes = (IsAuthenticated,)
    parser_classes = (MultiPartParser, FormParser)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "dispute_evidence"

    def post(self, request: Request, pk: int) -> Response:
        serializer = DisputeEvidenceCreateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        try:
            evidence = add_evidence(
                dispute_id=pk,
                actor_id=request.user.id,
                kind=data["kind"],
                text=data.get("text", ""),
                upload=data.get("file"),
            )
        except Dispute.DoesNotExist:
            return Response(
                {"code": "dispute_not_found", "detail": "No such dispute."},
                status=http.HTTP_404_NOT_FOUND,
            )
        except (StorageNotConfigured, BotoCoreError, ClientError):
            return Response(
                {
                    "code": "dispute_evidence_unavailable",
                    "detail": "Evidence storage is temporarily unavailable.",
                },
                status=http.HTTP_503_SERVICE_UNAVAILABLE,
            )
        except MAPPED_FAILURES as exc:
            return _dispute_error_response(exc)
        return Response(
            DisputeEvidenceSerializer(evidence).data, status=http.HTTP_201_CREATED
        )


class DisputeEvidenceUrlView(APIView):
    """Issue a short-lived signed URL for one evidence file.

    The bucket is private and its keys are never serialized, so this is the only
    route to the bytes. The URL expires in minutes: long enough to open the
    file, short enough that a link forwarded to somebody else is already dead.
    """

    permission_classes = (IsAuthenticated,)

    def get(self, request: Request, pk: int, evidence_id: int) -> Response:
        evidence = get_object_or_404(
            DisputeEvidence.objects.all(), pk=evidence_id, dispute_id=pk
        )
        try:
            url = evidence_download_url(
                evidence_id=evidence.pk,
                actor_id=request.user.id,
                is_staff=False,
            )
        except MAPPED_FAILURES as exc:
            return _dispute_error_response(exc)
        return Response(
            {
                "url": url,
                "kind": evidence.kind,
                "content_type": evidence.content_type,
            },
            headers={"Cache-Control": "no-store", "Referrer-Policy": "no-referrer"},
        )


