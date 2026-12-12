"""Journey API.

Endpoints:
  GET   /api/journeys                                   — list mine
  POST  /api/journeys                                   — create a draft
  GET   /api/journeys/<id>                              — retrieve
  PATCH /api/journeys/<id>                              — edit while editable
  POST  /api/journeys/<id>/publish                      — publish
  POST  /api/journeys/<id>/cancel                       — cancel
  POST  /api/journeys/<id>/pause                        — pause (owner)
  POST  /api/journeys/<id>/resume                       — resume (owner)
  PATCH /api/journeys/<id>/pricing                      — set or clear the price (owner)
  GET   /api/journeys/pricing-policy                    — is pricing on, and its bounds
  POST  /api/journeys/<journey_id>/legs/<leg_id>/proof  — upload a ticket proof
  POST  /api/journeys/<journey_id>/legs/<leg_id>/estimate — the traveler's own new time
  POST  /api/journeys/<journey_id>/legs/<leg_id>/progress/snooze — ask again later

Browsing other members' trips is `GET /api/discovery/trips` (L2A).
"""

from __future__ import annotations

import logging

from django.db import IntegrityError, transaction
from django.db.models import (
    Exists,
    OuterRef,
    Prefetch,
    Q,
)
from django.http import Http404
from django.shortcuts import get_object_or_404
from rest_framework import status
from rest_framework.parsers import MultiPartParser
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle, UserRateThrottle
from rest_framework.views import APIView

from apps.accounts.permissions import TermsAcceptedToWrite
from apps.core.pagination import paginated_array_response
from apps.core.storage import (
    ImageRejected,
    ext_for_content_type,
    image_bytes_match_extension,
    jpeg_without_metadata,
    make_key,
    put_object,
    storage_for,
)
from apps.core.throttles import GuestRateThrottle
from apps.locations.models import AirportLocalityMapping

from .models import (
    Journey,
    JourneyLeg,
    JourneyLegProof,
)
from .pricing import (
    PRICE_INVALID_CODE,
    JourneyPriceError,
    set_own_journey_price,
    traveler_pricing_policy,
)
from .serializers import (
    JourneyCreateSerializer,
    JourneyEstimateSerializer,
    JourneyListSerializer,
    JourneyLegProofSerializer,
    JourneyPricingSerializer,
    JourneyProgressReportSerializer,
    JourneyProgressSnoozeSerializer,
    JourneyReminderAnswerSerializer,
    JourneySerializer,
    JourneyUpdateSerializer,
)
from .progress import (
    ProgressError,
    pending_questions,
    progress_view,
    report_estimate,
    report_progress,
    retract_progress,
    snooze_question,
)
from .proofs import leg_requires_proof, proof_state_annotation
from .reminder_answers import ReminderAnswerError, answer_reminder
from .schedule_changes import (
    ScheduleChangeError,
    change_view,
    decide,
    journey_changes,
    preview_change,
    propose_change,
    sender_view,
    withdraw,
)
from .services import (
    JourneyDomainError,
    cancel_journey,
    journey_editability,
    pause_own_journey,
    publish_journey,
    resume_own_journey,
    validate_journey_verification_gates,
)
from .transport_rules import unavailable_sea_legs

MAX_UPLOAD_BYTES = 10 * 1024 * 1024

logger = logging.getLogger("apps.trips")


def _journey_queryset(*, include_proofs: bool = True):
    active_mapping = AirportLocalityMapping.objects.filter(
        active=True,
        is_primary=True,
        relationship_type=AirportLocalityMapping.RelationshipType.SERVED,
        locality__active=True,
    ).select_related("locality", "locality__parent")
    proof_queryset = JourneyLegProof.objects.select_related("leg__journey").order_by(
        "-created_at"
    )
    leg_prefetches = [
        Prefetch(
            "origin_place__airport_mappings",
            queryset=active_mapping,
            to_attr="_active_matching_mappings",
        ),
        Prefetch(
            "destination_place__airport_mappings",
            queryset=active_mapping,
            to_attr="_active_matching_mappings",
        ),
    ]
    if include_proofs:
        leg_prefetches.insert(0, Prefetch("proofs", queryset=proof_queryset))
    approved_proof = JourneyLegProof.objects.filter(
        leg_id=OuterRef("pk"), status=JourneyLegProof.Status.APPROVED
    )
    leg_queryset = (
        JourneyLeg.objects.select_related(
            "journey", "origin", "destination", "origin_place", "destination_place"
        )
        .annotate(
            has_approved_proof_value=Exists(approved_proof),
            proof_state_value=proof_state_annotation(),
        )
        .prefetch_related(*leg_prefetches)
        .order_by("position")
    )
    return Journey.objects.select_related(
        "traveler",
        "traveler__profile_photo",
        "start_location",
        "destination_location",
        "start_place",
        "destination_place",
    ).prefetch_related(
        Prefetch("legs", queryset=leg_queryset),
        "stop_details",
        Prefetch(
            "start_place__airport_mappings",
            queryset=active_mapping,
            to_attr="_active_matching_mappings",
        ),
        Prefetch(
            "destination_place__airport_mappings",
            queryset=active_mapping,
            to_attr="_active_matching_mappings",
        ),
    )


class JourneyListCreateView(APIView):
    """List the caller's journeys or create a new nested-leg draft."""

    permission_classes = (IsAuthenticated, TermsAcceptedToWrite)
    throttle_scope = "journey_routes"

    def get_throttles(self):
        if self.request.method == "POST":
            return [UserRateThrottle(), ScopedRateThrottle()]
        return super().get_throttles()

    def get(self, request: Request) -> Response:
        from .lifecycle import with_lifecycle
        queryset = with_lifecycle(
            _journey_queryset(include_proofs=False).filter(traveler=request.user)
        )
        status_filter = request.query_params.get("status")
        if status_filter:
            allowed_statuses = {choice for choice, _ in Journey.Status.choices}
            if status_filter not in allowed_statuses:
                return Response(
                    {"detail": "Unknown journey status."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            queryset = queryset.filter(lifecycle_status=status_filter)
        return paginated_array_response(
            request,
            # Journey's default ordering has no tie-break, so two journeys
            # created in the same instant could swap between pages.
            queryset.order_by("-created_at", "-pk"),
            serialize=lambda rows: JourneyListSerializer(
                rows, many=True, context={"request": request}
            ).data,
        )

    def post(self, request: Request) -> Response:
        serializer = JourneyCreateSerializer(
            data=request.data,
            context={"request": request},
        )
        serializer.is_valid(raise_exception=True)
        journey = serializer.save()
        journey = _journey_queryset().get(pk=journey.pk)
        return Response(
            JourneySerializer(journey, context={"request": request}).data,
            status=status.HTTP_201_CREATED,
        )


class JourneyDetailView(APIView):
    permission_classes = (IsAuthenticated,)

    def get(self, request: Request, pk: int) -> Response:
        # Draft and verification details belong to their traveler. Active
        # journeys are discoverable to authenticated marketplace users, with
        # coarse Location serialization and private proof fields redacted.
        from .lifecycle import with_lifecycle

        journey = get_object_or_404(
            with_lifecycle(_journey_queryset()).filter(
                Q(traveler=request.user) | Q(status__in=[Journey.Status.ACTIVE, Journey.Status.IN_PROGRESS])
            ),
            pk=pk,
        )
        if journey.traveler_id != request.user.id:
            from .lifecycle import discoverable
            if not discoverable(Journey.objects.filter(pk=journey.pk)).exists():
                raise Http404("Journey is not currently matchable.")
            try:
                validate_journey_verification_gates(journey)
            except JourneyDomainError as exc:
                raise Http404("Journey is not currently matchable.") from exc
            # A sea leg whose switch or crossing is closed closes the journey
            # here too, exactly as listings and offers do (spec 5.3).
            if unavailable_sea_legs(journey.legs.all()):
                raise Http404("Journey is not currently matchable.")
        return Response(
            JourneySerializer(
                journey,
                context={
                    "request": request,
                    # The owner is told whether they may edit, and when they
                    # may not, why. A hidden button explains nothing.
                    "editability": (
                        journey_editability(journey, actor=request.user)
                        if journey.traveler_id == request.user.id
                        else None
                    ),
                },
            ).data
        )

    def patch(self, request: Request, pk: int) -> Response:
        """Rewrite an editable journey's route, times, capacity and notes.

        The client sends the whole chain, exactly as on create. A route is
        only meaningful whole: inserting one stop changes two segments, and a
        partial patch of one of them describes a route that never existed.
        """

        journey = get_object_or_404(Journey, pk=pk)
        blocked = journey_editability(journey, actor=request.user)
        if not blocked.editable:
            return Response(
                {"code": blocked.code, "detail": blocked.message, "status": journey.status},
                status=(
                    status.HTTP_403_FORBIDDEN
                    if blocked.code == "journey_not_owned"
                    else status.HTTP_409_CONFLICT
                ),
            )

        serializer = JourneyUpdateSerializer(
            instance=journey,
            data=request.data,
            context={"request": request},
        )
        serializer.is_valid(raise_exception=True)
        try:
            serializer.save()
        except JourneyDomainError as exc:
            return Response(
                {"code": exc.code, "detail": exc.message},
                status=(
                    status.HTTP_403_FORBIDDEN
                    if exc.code == "journey_not_owned"
                    else status.HTTP_409_CONFLICT
                ),
            )
        except JourneyPriceError as exc:
            # Only when the stored price or the switch moved between the
            # serializer's check and the locked write.
            return Response(exc.as_payload(), status=status.HTTP_409_CONFLICT)

        change = serializer.route_change
        fresh = _journey_queryset().get(pk=journey.pk)
        return Response(
            {
                **JourneySerializer(
                    fresh,
                    context={
                        "request": request,
                        "editability": journey_editability(fresh, actor=request.user),
                    },
                ).data,
                # Not decoration: an edit that sent a reviewed boarding pass
                # back to the queue has changed when this journey can go live,
                # and the traveller has to hear it from the response that did
                # it rather than from a publish refusal days later.
                "route_change": {
                    "legs_created": change.legs_created,
                    "legs_updated": change.legs_updated,
                    "legs_removed": change.legs_removed,
                    "proofs_reset_for_review": change.proofs_reset_for_review,
                    "proofs_discarded": change.proofs_discarded,
                },
            }
        )


class JourneyPublishView(APIView):
    permission_classes = (IsAuthenticated, TermsAcceptedToWrite)

    def post(self, request: Request, pk: int) -> Response:
        journey = get_object_or_404(Journey, pk=pk)
        try:
            journey = publish_journey(journey=journey, actor=request.user)
        except JourneyDomainError as exc:
            response_status = (
                status.HTTP_403_FORBIDDEN
                if exc.code == "journey_not_owned"
                else status.HTTP_409_CONFLICT
            )
            return Response(
                {"code": exc.code, "detail": exc.message},
                status=response_status,
            )
        journey = _journey_queryset().get(pk=journey.pk)
        return Response(JourneySerializer(journey, context={"request": request}).data)


class JourneyCancelView(APIView):
    permission_classes = (IsAuthenticated,)

    def post(self, request: Request, pk: int) -> Response:
        journey = get_object_or_404(Journey, pk=pk)
        try:
            result = cancel_journey(journey=journey, actor=request.user)
        except JourneyDomainError as exc:
            response_status = (
                status.HTTP_403_FORBIDDEN
                if exc.code == "journey_not_owned"
                else status.HTTP_409_CONFLICT
            )
            return Response(
                {"code": exc.code, "detail": exc.message},
                status=response_status,
            )
        journey = _journey_queryset().get(pk=result.journey.pk)
        return Response(
            {
                "journey": JourneySerializer(
                    journey,
                    context={"request": request},
                ).data,
                "released_allocations": result.released_allocations,
                "changed": result.changed,
            }
        )


class _JourneyPauseView(APIView):
    """Owner pause and resume (spec 5.7). Both are idempotent."""

    permission_classes = (IsAuthenticated,)
    action = None

    def post(self, request: Request, pk: int) -> Response:
        journey = get_object_or_404(Journey, pk=pk)
        try:
            journey = type(self).action(journey=journey, actor=request.user)
        except JourneyDomainError as exc:
            return Response(
                {"code": exc.code, "detail": exc.message},
                status=(
                    status.HTTP_403_FORBIDDEN
                    if exc.code == "journey_not_owned"
                    else status.HTTP_409_CONFLICT
                ),
            )
        journey = _journey_queryset().get(pk=journey.pk)
        return Response(JourneySerializer(journey, context={"request": request}).data)


class JourneyPauseView(_JourneyPauseView):
    action = staticmethod(pause_own_journey)


class JourneyResumeView(_JourneyPauseView):
    action = staticmethod(resume_own_journey)


class JourneyPricingView(APIView):
    """The owner sets, changes or clears the price (spec 8).

    Allowed while the journey can still be offered on, even once the route
    itself is locked by a pending offer or a deal: a price change reaches only
    offers created afterwards, so it cannot move anything already agreed.
    """

    permission_classes = (IsAuthenticated,)

    def patch(self, request: Request, pk: int) -> Response:
        journey = get_object_or_404(Journey, pk=pk)
        body = JourneyPricingSerializer(data=request.data)
        body.is_valid(raise_exception=True)
        try:
            journey = set_own_journey_price(
                journey_id=journey.pk,
                actor=request.user,
                price=body.validated_data["price"],
            )
        except JourneyPriceError as exc:
            if exc.code == "journey_not_owned":
                response_status = status.HTTP_403_FORBIDDEN
            elif exc.code == PRICE_INVALID_CODE:
                response_status = status.HTTP_400_BAD_REQUEST
            else:
                response_status = status.HTTP_409_CONFLICT
            return Response(exc.as_payload(), status=response_status)
        fresh = _journey_queryset().get(pk=journey.pk)
        return Response(
            JourneySerializer(
                fresh,
                context={
                    "request": request,
                    "editability": journey_editability(fresh, actor=request.user),
                },
            ).data
        )


class JourneyPricingPolicyView(APIView):
    """What the route editor needs before it offers a price field.

    The switch and the two typo-guard ceilings, read at the moment of the
    request. Off is a normal answer, not an error: the editor renders its
    "not available" state from it.
    """

    permission_classes = (IsAuthenticated,)

    def get(self, request: Request) -> Response:
        policy = traveler_pricing_policy()
        return Response(
            {
                "enabled": policy is not None,
                "currency": "EUR",
                "max_price_per_kg_eur_cents": (
                    policy.max_price_per_kg_eur_cents if policy else None
                ),
                "max_min_price_eur_cents": (
                    policy.max_min_price_eur_cents if policy else None
                ),
            }
        )


class JourneyLegProofCreateView(APIView):
    """Private ticket proof for one flight or sea leg of the caller's own draft.

    Every refusal here carries a machine code. The screen on the other end is
    a phone with one image on it, and "something went wrong" is the difference
    between a traveller who crops their boarding pass and one who gives up —
    which is exactly what the Phase 8F-A device QA found.
    """

    permission_classes = (IsAuthenticated,)
    parser_classes = (MultiPartParser,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "media_upload"

    _ALLOWED_KINDS = {
        "ticket",
        "boarding_pass",
        "booking_confirmation",
    }

    @staticmethod
    def _error(code: str, detail: str, http_status: int) -> Response:
        return Response({"code": code, "detail": detail}, status=http_status)

    def post(self, request: Request, journey_pk: int, leg_pk: int) -> Response:
        leg = get_object_or_404(
            JourneyLeg.objects.select_related("journey"),
            pk=leg_pk,
            journey_id=journey_pk,
        )
        if leg.journey.traveler_id != request.user.pk:
            return self._error(
                "journey_not_owned",
                "Only the journey owner can add ticket proof.",
                status.HTTP_403_FORBIDDEN,
            )
        if not leg_requires_proof(leg):
            return self._error(
                "proof_not_required",
                "This leg needs no ticket proof.",
                status.HTTP_400_BAD_REQUEST,
            )
        if leg.journey.status not in {
            Journey.Status.DRAFT,
            Journey.Status.PENDING_VERIFICATION,
        }:
            return self._error(
                "journey_proof_upload_closed",
                "Proof can only be added before journey publication.",
                status.HTTP_409_CONFLICT,
            )

        upload = request.FILES.get("photo")
        if upload is None:
            return self._error(
                "proof_file_missing",
                "Send the file under the 'photo' field.",
                status.HTTP_400_BAD_REQUEST,
            )
        if upload.size > MAX_UPLOAD_BYTES:
            return self._error(
                "proof_file_too_large",
                "File exceeds 10 MiB.",
                status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
            )
        ext = ext_for_content_type(upload.content_type or "")
        if ext is None:
            return self._error(
                "proof_media_type_unsupported",
                "Only JPEG / PNG / WebP images are allowed.",
                status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            )
        body = upload.read()
        try:
            if not image_bytes_match_extension(body, ext):
                raise ImageRejected("declared type does not match")
            body = jpeg_without_metadata(body)
        except ImageRejected:
            return self._error(
                "proof_media_type_unsupported",
                "File content is not a valid image of the declared type.",
                status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            )

        kind = request.data.get("kind") or "ticket"
        if kind not in self._ALLOWED_KINDS:
            return self._error(
                "proof_kind_unknown",
                "Unknown ticket proof kind.",
                status.HTTP_400_BAD_REQUEST,
            )

        idempotency_key = str(request.data.get("idempotency_key") or "").strip()[:64]
        if idempotency_key:
            # A retry after a timeout must re-attach to the row the first
            # attempt may already have written, not add a second copy of the
            # same boarding pass to a reviewer's queue.
            existing = JourneyLegProof.objects.filter(
                leg=leg, idempotency_key=idempotency_key
            ).first()
            if existing is not None:
                return Response(
                    JourneyLegProofSerializer(
                        existing,
                        context={"request": request},
                    ).data,
                    status=status.HTTP_200_OK,
                )

        # The private media bucket Django's own credential owns. Not the
        # KYC bucket: that belongs to the Go KYC service's key, which is how
        # every deployed proof upload came to 500 before Phase 8F-A.
        bucket = storage_for("proof").require_bucket()
        key = make_key(f"journeys/{journey_pk}/legs/{leg_pk}/proofs", "jpg")
        try:
            put_object(
                bucket=bucket,
                key=key,
                body=body,
                content_type="image/jpeg",
            )
        except Exception:
            # The provider's own message names buckets, keys and credentials.
            # It goes to the log with the request id and never to the phone.
            logger.exception(
                "ticket proof upload failed",
                extra={"journey_id": journey_pk, "journey_leg_id": leg_pk},
            )
            return self._error(
                "proof_storage_unavailable",
                "Proof storage is temporarily unavailable.",
                status.HTTP_503_SERVICE_UNAVAILABLE,
            )
        try:
            with transaction.atomic():
                # The upload itself must not hold either route lock.
                journey = Journey.objects.select_for_update(no_key=True).filter(
                    pk=journey_pk, traveler_id=request.user.pk,
                    status__in=(Journey.Status.DRAFT, Journey.Status.PENDING_VERIFICATION),
                ).first()
                if journey is not None and JourneyLeg.objects.select_for_update(no_key=True).filter(
                    pk=leg_pk, journey=journey, updated_at=leg.updated_at
                ).exists():
                    proof = JourneyLegProof.objects.create(
                        leg=leg,
                        bucket=bucket,
                        object_key=key,
                        content_type="image/jpeg",
                        bytes=len(body),
                        kind=kind,
                        idempotency_key=idempotency_key,
                    )
                else:
                    proof = None
        except IntegrityError:
            # A concurrent retry already attached its own object.
            proof = JourneyLegProof.objects.filter(
                leg=leg, idempotency_key=idempotency_key
            ).first() if idempotency_key else None
            if proof is None:
                raise

        if proof is None or proof.object_key != key:
            try:
                storage_for("proof").delete(key)
            except Exception:
                logger.exception("Unused ticket upload cleanup failed", extra={"journey_leg_id": leg_pk})
            if proof is None:
                return self._error(
                    "leg_changed_since_opened",
                    "The trip changed. Check the details before uploading this ticket again.",
                    status.HTTP_409_CONFLICT,
                )
            return Response(
                JourneyLegProofSerializer(proof, context={"request": request}).data,
                status=status.HTTP_200_OK,
            )
        return Response(
            JourneyLegProofSerializer(
                proof,
                context={"request": request},
            ).data,
            status=status.HTTP_201_CREATED,
        )


def _progress_row(row) -> dict:
    return {
        "id": row.pk,
        "leg_id": row.leg_id,
        "kind": row.kind,
        "source": row.source,
        "reported_at": row.reported_at,
        "retracted_at": row.retracted_at,
    }


def _progress_refusal(exc: ProgressError) -> Response:
    return Response(exc.as_payload(), status=exc.http_status)


class JourneyProgressView(APIView):
    """The owner's per-leg reports and the server-authored next actions (spec 11)."""

    permission_classes = (IsAuthenticated,)

    def get(self, request: Request, pk: int) -> Response:
        journey = get_object_or_404(Journey, pk=pk)
        if journey.traveler_id != request.user.pk:
            return Response(
                {"code": "journey_not_owned", "detail": "Only the journey owner can read its progress."},
                status=status.HTTP_403_FORBIDDEN,
            )
        return Response(progress_view(journey))


class JourneyLegProgressView(APIView):
    """`POST`: "at the port", "departed" or "arrived" for one leg. Owner only."""

    permission_classes = (IsAuthenticated,)

    def post(self, request: Request, journey_pk: int, leg_pk: int) -> Response:
        get_object_or_404(Journey, pk=journey_pk)
        body = JourneyProgressReportSerializer(data=request.data)
        body.is_valid(raise_exception=True)
        try:
            result = report_progress(
                journey_id=journey_pk,
                leg_id=leg_pk,
                actor=request.user,
                kind=body.validated_data["kind"],
            )
        except ProgressError as exc:
            return _progress_refusal(exc)
        return Response(
            _progress_row(result.progress),
            status=status.HTTP_201_CREATED if result.created else status.HTTP_200_OK,
        )


class JourneyLegEstimateView(APIView):
    """`POST`: the traveler's own new departure or arrival time (R3)."""

    permission_classes = (IsAuthenticated,)

    def post(self, request: Request, journey_pk: int, leg_pk: int) -> Response:
        get_object_or_404(Journey, pk=journey_pk)
        body = JourneyEstimateSerializer(data=request.data)
        body.is_valid(raise_exception=True)
        try:
            journey = report_estimate(
                journey_id=journey_pk,
                leg_id=leg_pk,
                actor=request.user,
                **body.validated_data,
            )
        except ProgressError as exc:
            return _progress_refusal(exc)
        return Response(progress_view(journey))


class JourneyLegProgressSnoozeView(APIView):
    """`POST`: ask the departure or arrival question again later (R3)."""

    permission_classes = (IsAuthenticated,)

    def post(self, request: Request, journey_pk: int, leg_pk: int) -> Response:
        get_object_or_404(Journey, pk=journey_pk)
        body = JourneyProgressSnoozeSerializer(data=request.data)
        body.is_valid(raise_exception=True)
        try:
            journey = snooze_question(
                journey_id=journey_pk,
                leg_id=leg_pk,
                actor=request.user,
                kind=body.validated_data["kind"],
            )
        except ProgressError as exc:
            return _progress_refusal(exc)
        return Response(progress_view(journey))


class JourneyReminderAnswerView(APIView):
    """`POST`: a reminder push's buttons answer without opening the app (R3).

    The signed capability in the body is the authority, so no member token is
    read: a stale Authorization header must not turn this into a 401. The
    view is counted on the guest bucket, by address.
    """

    permission_classes = (AllowAny,)
    authentication_classes = ()
    throttle_classes = (GuestRateThrottle,)

    def post(self, request: Request) -> Response:
        body = JourneyReminderAnswerSerializer(data=request.data)
        body.is_valid(raise_exception=True)
        try:
            result = answer_reminder(
                token=body.validated_data["token"],
                answer=body.validated_data["answer"],
            )
        except ReminderAnswerError as exc:
            return Response(
                {"code": exc.code, "detail": exc.message},
                status=exc.http_status,
            )
        except ProgressError as exc:
            return _progress_refusal(exc)
        return Response(result)


class JourneyProgressRetractView(APIView):
    """`POST`: take a report back within ten minutes of making it."""

    permission_classes = (IsAuthenticated,)

    def post(self, request: Request, pk: int, progress_pk: int) -> Response:
        get_object_or_404(Journey, pk=pk)
        try:
            row = retract_progress(
                journey_id=pk, progress_id=progress_pk, actor=request.user
            )
        except ProgressError as exc:
            return _progress_refusal(exc)
        return Response(_progress_row(row))


class JourneyProgressPendingView(APIView):
    """The reminder questions due for the caller right now, for Home."""

    permission_classes = (IsAuthenticated,)

    def get(self, request: Request) -> Response:
        return Response({"results": pending_questions(request.user)})


# --- schedule changes (spec 12, L9A) -----------------------------------------


def _schedule_refusal(exc: ScheduleChangeError) -> Response:
    return Response(exc.as_payload(), status=exc.http_status)


def _owned_journey(request: Request, pk: int) -> Journey | Response:
    journey = get_object_or_404(Journey, pk=pk)
    if journey.traveler_id != request.user.pk:
        return Response(
            {"code": "journey_not_owned", "detail": "Only the journey owner can see this."},
            status=status.HTTP_403_FORBIDDEN,
        )
    return journey


class JourneyScheduleChangesView(APIView):
    """`GET` the journey's schedule changes; `POST` new times. Owner only.

    The body is `{"legs": [{"id", "depart_at", "arrive_at"}], "reason"}` with
    the legs whose times change. The answer is the change: `applied` when no
    parcel needed its sender's agreement, otherwise `pending_senders`.
    """

    permission_classes = (IsAuthenticated,)

    def get(self, request: Request, pk: int) -> Response:
        journey = _owned_journey(request, pk)
        if isinstance(journey, Response):
            return journey
        return Response({"results": journey_changes(journey)})

    def post(self, request: Request, pk: int) -> Response:
        get_object_or_404(Journey, pk=pk)
        try:
            change = propose_change(
                journey_id=pk,
                actor=request.user,
                legs=request.data.get("legs"),
                reason=request.data.get("reason"),
            )
        except ScheduleChangeError as exc:
            return _schedule_refusal(exc)
        return Response(change_view(change), status=status.HTTP_201_CREATED)


class JourneyScheduleChangePreviewView(APIView):
    """`POST` the same body as a change: what it would do, nothing written."""

    permission_classes = (IsAuthenticated,)

    def post(self, request: Request, pk: int) -> Response:
        get_object_or_404(Journey, pk=pk)
        try:
            preview = preview_change(
                journey_id=pk, actor=request.user, legs=request.data.get("legs")
            )
        except ScheduleChangeError as exc:
            return _schedule_refusal(exc)
        return Response(preview)


class JourneyScheduleChangeWithdrawView(APIView):
    """`POST`: the traveler takes back new times that are still waiting."""

    permission_classes = (IsAuthenticated,)

    def post(self, request: Request, pk: int, change_pk: int) -> Response:
        get_object_or_404(Journey, pk=pk)
        try:
            change = withdraw(journey_id=pk, change_id=change_pk, actor=request.user)
        except ScheduleChangeError as exc:
            return _schedule_refusal(exc)
        return Response(change_view(change))


def _sender_deal(request: Request, pk: int):
    from apps.deals.models import Deal

    return get_object_or_404(
        Deal.objects.select_related(
            "delivery_request__pickup_place", "delivery_request__delivery_place"
        ),
        pk=pk,
        sender_id=request.user.pk,
    )


class DealScheduleChangeView(APIView):
    """`GET`, for the sender: the latest new times that touched this parcel."""

    permission_classes = (IsAuthenticated,)

    def get(self, request: Request, pk: int) -> Response:
        return Response(sender_view(_sender_deal(request, pk)))


class DealScheduleChangeAnswerView(APIView):
    """`POST .../schedule-change/accept|decline`. The action is in the path."""

    permission_classes = (IsAuthenticated,)
    ACTIONS = ("accept", "decline")

    def post(self, request: Request, pk: int, action: str) -> Response:
        if action not in self.ACTIONS:
            raise Http404
        deal = _sender_deal(request, pk)
        try:
            decide(deal_id=deal.pk, actor=request.user, accept=action == "accept")
        except ScheduleChangeError as exc:
            return _schedule_refusal(exc)
        return Response(sender_view(_sender_deal(request, pk)))
