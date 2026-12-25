"""Parcels API.

Endpoints:
  GET  /api/parcels                         — list (mine, ?status=, ?kind=)
  POST /api/parcels/media                   — stage the required item photo
  POST /api/parcels/delivery/v1             — create a canonical-place request
  GET  /api/parcels/<id>                    — retrieve
  PATCH /api/parcels/<id>                   — update (owner only, while open)
  POST /api/parcels/<id>/cancel             — cancel (owner only, while open)
  POST /api/parcels/<id>/media              — attach a further photo
  GET  /api/parcels/<id>/media/<mid>/url    — short-lived signed read

Per CLAUDE.md G6: every state change publishes via
`redis_bus.publish_after_commit`.
"""

from __future__ import annotations

import hashlib
import json
import logging

from django.conf import settings
from django.db import IntegrityError, transaction
from django.db.models import Model
from django.http import Http404
from django.shortcuts import get_object_or_404
from django.utils import timezone
from rest_framework import status
from rest_framework.parsers import MultiPartParser
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from apps.accounts.blocks import not_blocked_with
from apps.accounts.permissions import (
    AccountNotLeavingToWrite,
    EmailVerifiedToWrite,
    TermsAcceptedToWrite,
)
from apps.core import channels, redis_bus
from apps.core.business_settings import NoActiveBusinessSettings
from apps.core.pagination import paginated_array_response
from apps.core.party_money import SENDER, seen_by
from apps.core.prepared import prepared_read
from apps.core.storage import (
    ImageRejected,
    ext_for_content_type,
    image_bytes_match_extension,
    jpeg_without_metadata,
    make_key,
    put_object,
    s3_client,
    square_jpeg_without_metadata,
    storage_for,
    store_for_bucket,
)

from apps.deals.models import Deal
from apps.discovery.listings import listable_requests
from apps.finance.models import PaymentOrder
from apps.finance.policy import InvalidPaymentPolicy, phase3_policy
from apps.finance.serializers import PaymentOrderSummarySerializer
from apps.finance.services import (
    FinanceError,
    ensure_posting_deposit_order,
)
from apps.locations.models import attach_places
from apps.matching.policy import InvalidPhase2Policy
from apps.matching.posting_pricing import (
    draft_request as posting_draft_request,
    quote_posting_price,
)
from apps.matching.pricing import PricingError

from .models import DeliveryRequest, ParcelMedia, ParcelRequest
from .lifecycle import with_lifecycle
from .products import declare_products
from .proofs import attach_product_proofs
from .serializers import (
    DeliveryV1CreateSerializer,
    ParcelMediaSerializer,
    ParcelRequestSerializer,
    ParcelUpdateSerializer,
    TravelerAlertsSerializer,
)
from .services import (
    ParcelCancellationForbidden,
    ParcelHasDeal,
    ParcelNotCancellable,
    ParcelNotUpdatable,
    ParcelRouteCountryChanged,
    ParcelRouteTooFar,
    ParcelUpdateForbidden,
    ParcelUpdateHasDeal,
    cancel_delivery_request,
    update_delivery_request,
)

logger = logging.getLogger(__name__)

MAX_UPLOAD_BYTES = 10 * 1024 * 1024  # 10 MiB cap, V1 (client should pre-resize)


def _error(code: str, detail: str, http_status: int, **extra) -> Response:
    """A refusal the client can branch on without reading English."""

    return Response({"code": code, "detail": detail, **extra}, status=http_status)


class _RejectedUpload(Exception):
    """An image the server will not accept, with the answer already shaped."""

    def __init__(self, response: Response):
        self.response = response


def _read_image_upload(request: Request, *, field: str = "photo"):
    """Validate one uploaded image and return the JPEG the server stores.

    Two parcel endpoints accept an image and each has to make the same four
    judgements. Sharing them is not only less code: it is the only way the
    *bytes* check cannot be forgotten on one of them. A declared content type
    is a claim by the caller, so Pillow parses the real header and the
    declaration is believed only when it agrees.
    """

    upload = request.FILES.get(field)
    if upload is None:
        raise _RejectedUpload(
            _error(
                "parcel_photo_missing",
                "Send the file under the '" + field + "' field.",
                status.HTTP_400_BAD_REQUEST,
            )
        )
    if upload.size > MAX_UPLOAD_BYTES:
        raise _RejectedUpload(
            _error(
                "parcel_photo_too_large",
                "File exceeds 10 MiB.",
                status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                max_bytes=MAX_UPLOAD_BYTES,
            )
        )
    ext = ext_for_content_type(upload.content_type or "")
    if ext is None:
        raise _RejectedUpload(
            _error(
                "parcel_photo_media_type_unsupported",
                "Only JPEG / PNG / WebP images are allowed.",
                status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            )
        )
    body = upload.read()
    try:
        if not image_bytes_match_extension(body, ext):
            raise ImageRejected("declared type does not match")
        return jpeg_without_metadata(body)
    except ImageRejected:
        raise _RejectedUpload(
            _error(
                "parcel_photo_media_type_unsupported",
                "File content is not a valid image of the declared type.",
                status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            )
        ) from None


def _store_image(*, key_prefix: str, body: bytes):
    """Write one image to the private parcel bucket, or refuse cleanly.

    The bucket is ``S3_BUCKET_PARCEL`` — Django's own credential, the same
    private media bucket that already holds flight proof and dispute
    evidence. Emphatically **not** ``S3_BUCKET_KYC``: that bucket belongs to
    the Go KYC service's key, and pointing Django at it is precisely the
    mistake that made every deployed flight-proof upload answer 500 before
    Phase 8F-A. An item photo is marketplace evidence, not identity evidence,
    and the two must not share a credential or a retention policy.
    """

    bucket = storage_for("parcel").require_bucket()
    key = make_key(key_prefix, "jpg")
    try:
        put_object(bucket=bucket, key=key, body=body, content_type="image/jpeg")
    except Exception:
        # The provider's message names buckets, keys and credentials. It goes
        # to the log with the request id and never to the phone.
        logger.exception("parcel photo upload failed", extra={"prefix": key_prefix})
        raise _RejectedUpload(
            _error(
                "parcel_photo_storage_unavailable",
                "Photo storage is temporarily unavailable.",
                status.HTTP_503_SERVICE_UNAVAILABLE,
            )
        ) from None
    return bucket, key


#: The side, in pixels, of the copy lists draw: 96 points at three pixels a point.
SMALL_PHOTO_SIDE = 288


def _store_small_copy(*, key_prefix: str, body: bytes) -> str:
    """Store the list-sized copy of a stored photo; its key, or "" when that fails.

    Without it lists show the full photo, so a failure never refuses the upload.
    """

    try:
        small = square_jpeg_without_metadata(body, size=SMALL_PHOTO_SIDE, quality=80)
        return _store_image(key_prefix=key_prefix, body=small)[1]
    except (ImageRejected, _RejectedUpload):
        return ""


def _delete_stored(bucket: str, *keys: str) -> None:
    store = store_for_bucket(bucket, default="parcel")
    for key in filter(None, keys):
        try:
            store.delete(key)
        except Exception:
            logger.exception("unused parcel photo was not deleted")


@prepared_read
def _requests(*, pk, sender_id, kinds, statuses):
    """Requests with what `ParcelRequestSerializer` reads, except their places."""

    queryset = with_lifecycle(ParcelRequest.objects.all())
    if pk is not None:
        queryset = queryset.filter(pk=pk)
    if sender_id is not None:
        queryset = queryset.filter(sender_id=sender_id)
    if kinds is not None:
        queryset = queryset.filter(kind__in=kinds)
    if statuses is not None:
        queryset = queryset.filter(lifecycle_status__in=statuses)
    return (
        queryset.select_related(
            "sender",
            "deliveryrequest",
            "deliveryrequest__pickup_location",
            "deliveryrequest__delivery_location",
        )
        .prefetch_related("media", "deliveryrequest__deals")
        # Same stable tie-break the open search uses, so paging a sender's
        # own requests cannot repeat or skip a row.
        .order_by("-created_at", "-pk")
    )


def _attach_request_places(parcels) -> None:
    deliveries = [
        parcel.deliveryrequest for parcel in parcels if hasattr(parcel, "deliveryrequest")
    ]
    attach_places((deliveries, "pickup_place", "delivery_place"))


def _request_or_404(pk: int, *, sender_id: int | None = None) -> ParcelRequest:
    parcels = _requests(pk=pk, sender_id=sender_id, kinds=None, statuses=None)[:1]
    if not parcels:
        raise Http404("No ParcelRequest matches the given query.")
    _attach_request_places(parcels)
    return parcels[0]


def _serialize(parcel, request: Request, *, many: bool = False):
    return ParcelRequestSerializer(
        parcel,
        many=many,
        context={"request": request},
    )


class ParcelListView(APIView):
    permission_classes = (IsAuthenticated,)

    def get(self, request: Request) -> Response:
        params = request.query_params
        delivery = ParcelRequest.Kind.DELIVERY.value

        def serialize(rows):
            _attach_request_places(rows)
            return _serialize(rows, request, many=True).data

        return paginated_array_response(
            request,
            _requests(
                pk=None,
                sender_id=request.user.pk,
                kinds=[delivery],
                statuses=[params["status"]] if params.get("status") else None,
            )
            if params.get("kind") in (None, "", delivery)
            else [],
            serialize=serialize,
        )


class _DepositRefused(Exception):
    """Carries a finance refusal out of the create transaction, rolling it back.

    A request whose deposit cannot be priced or charged must not survive: it
    would sit `awaiting_deposit` forever with nothing to pay. Raising inside the
    atomic block unwinds the request, the photo attachment and the order
    together, before anything has been published.
    """

    def __init__(self, cause: FinanceError):
        super().__init__(str(cause))
        self.cause = cause


def _finance_refusal_response(exc: FinanceError) -> Response:
    payload = {"code": getattr(exc, "code", "finance_error"), "detail": str(exc)}
    details = getattr(exc, "details", None)
    if callable(details):
        payload.update(details())
    return Response(payload, status=status.HTTP_400_BAD_REQUEST)


def _operation_hash(data: dict) -> str:
    # DRF normalises decimals and datetimes. Use relation ids, never a model's
    # display text (which changes independently of the sender's request).
    encoded = json.dumps(
        data,
        sort_keys=True,
        default=lambda value: value.pk if isinstance(value, Model) else str(value),
    )
    return hashlib.sha256(encoded.encode()).hexdigest()


def _posting_response(request, parcel, deposit_order, pricing, http_status):
    current = _request_or_404(parcel.pk, sender_id=request.user.pk)
    payload = _serialize(current, request).data
    payload["posting_deposit"] = (
        PaymentOrderSummarySerializer(deposit_order).data
        if deposit_order is not None
        else None
    )
    payload["pricing"] = seen_by(SENDER, pricing)
    return Response(payload, status=http_status)


def _replay(request, parcel, operation_hash):
    if parcel.client_operation_hash != operation_hash:
        return _error(
            "idempotency_key_reused",
            "This key was used for a different request.",
            status.HTTP_409_CONFLICT,
            parcel_id=parcel.pk,
        )
    deposit = (
        PaymentOrder.objects.filter(
            delivery_request_id=parcel.pk,
            owner=request.user,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        )
        .exclude(status=PaymentOrder.Status.CANCELLED)
        .first()
    )
    return _posting_response(
        request, parcel, deposit, parcel.client_operation_pricing, status.HTTP_200_OK
    )


class DeliveryV1CreateView(APIView):
    # V1 specification: sender launch verification is email-only (L18A). The
    # permission refuses before anything is validated or written; a Google
    # account arrives verified, and `POST /api/auth/verify-email/resend` sends
    # a new code.
    permission_classes = (
        IsAuthenticated,
        AccountNotLeavingToWrite,
        EmailVerifiedToWrite,
        TermsAcceptedToWrite,
    )

    def post(self, request: Request) -> Response:
        serializer = DeliveryV1CreateSerializer(
            data=request.data,
            context={"request": request},
        )
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        key = data.pop("idempotency_key", "")
        operation_hash = _operation_hash(data) if key else ""
        if serializer.previous is not None:
            return _replay(request, serializer.previous, operation_hash)
        pickup_location = data.get("pickup_location")
        delivery_location = data.get("delivery_location")
        pickup_place = data["pickup_place"]
        delivery_place = data["delivery_place"]

        # The request is created unpublished and becomes discoverable only when
        # a reconciled payment of its full price says so: the client never
        # asserts that it paid. The payment policy must be readable to take one.
        try:
            phase3_policy()
        except (NoActiveBusinessSettings, InvalidPaymentPolicy) as exc:
            return Response(
                {
                    "code": getattr(exc, "code", "payment_policy_unavailable"),
                    "detail": str(exc),
                },
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

        try:
            return self._create(
                request=request,
                data=data,
                key=key,
                operation_hash=operation_hash,
                pickup_place=pickup_place,
                delivery_place=delivery_place,
                pickup_location=pickup_location,
                delivery_location=delivery_location,
            )
        except _DepositRefused as refusal:
            return _finance_refusal_response(refusal.cause)
        except IntegrityError as exc:
            # Only recover the operation-key race, after the failed insert
            # has rolled back. Other constraints still surface their errors.
            diag = getattr(exc.__cause__, "diag", None)
            if not key or getattr(diag, "constraint_name", None) != "parcel_unique_client_operation":
                raise
            previous = ParcelRequest.objects.get(
                sender=request.user, client_operation_key=key
            )
            return _replay(request, previous, operation_hash)

    def _create(
        self,
        *,
        request: Request,
        data: dict,
        key: str,
        operation_hash: str,
        pickup_place,
        delivery_place,
        pickup_location,
        delivery_location,
    ) -> Response:
        with transaction.atomic():
            from apps.accounts.deletion import refuse_leaving

            # Account deletion waits for open requests: holding the member's
            # row means this one commits before deletion looks, or not at all.
            member = refuse_leaving(request.user.pk)
            if member is None or not member.is_active:
                return Response(
                    {"detail": "This account is no longer active.", "code": "account_inactive"},
                    status=status.HTTP_403_FORBIDDEN,
                )
            # A concurrent create can have committed while this one waited
            # for the sender lock. Its photo is now attached, so check first.
            if key:
                previous = ParcelRequest.objects.filter(
                    sender=request.user, client_operation_key=key
                ).first()
                if previous is not None:
                    return _replay(request, previous, operation_hash)

            # The catalogue rules are re-checked under the lock, after a
            # duplicate operation key has had its chance to replay: a retry
            # whose category has since been disabled must still answer with
            # the request it already created.
            declaration = declare_products(
                products=data["products"],
                attrs=data,
                delivery_place=delivery_place,
                lock=True,
            )
            # The fixed price (FP): computed here, by the server, from the
            # locked declaration, because the sender pays it before a row is
            # published and a client cannot be trusted with any part of it.
            # The effective weight is resolved once and is what is stored.
            try:
                weight_kg = declaration.facts.weight_kg
                price_quote = quote_posting_price(
                    delivery_request=posting_draft_request(
                        pickup_place=pickup_place,
                        delivery_place=delivery_place,
                        actual_weight_kg=weight_kg,
                        length_cm=data.get("length_cm"),
                        width_cm=data.get("width_cm"),
                        height_cm=data.get("height_cm"),
                        ready_window_end=data["ready_window_end"],
                        deadline_at=data["deadline_at"],
                    ),
                )
            except (
                PricingError,
                InvalidPhase2Policy,
                NoActiveBusinessSettings,
            ) as exc:
                return Response(
                    {
                        "code": getattr(exc, "code", "pricing_unavailable"),
                        "detail": str(exc),
                    },
                    status=status.HTTP_503_SERVICE_UNAVAILABLE,
                )

            # Re-read the staged photo under a row lock. The serializer
            # already checked that it is this sender's and unattached, but
            # two creates racing on one staged id would otherwise both pass
            # validation and the second would silently steal the first
            # request's photo. Locking here makes the loser lose visibly.
            photo = (
                ParcelMedia.objects.select_for_update()
                .filter(
                    pk=data["item_photo_media"].pk,
                    uploaded_by_id=request.user.pk,
                    purpose=ParcelMedia.Purpose.ITEM_PHOTO,
                    parcel__isnull=True,
                )
                .first()
            )
            if photo is None:
                return Response(
                    {
                        "item_photo_media_id": [
                            "This item photo is no longer available. "
                            "Upload the photo again."
                        ],
                        "code": "parcel_item_photo_unavailable",
                    },
                    status=status.HTTP_400_BAD_REQUEST,
                )
            parcel = DeliveryRequest.objects.create(
                sender=request.user,
                client_operation_key=key,
                client_operation_hash=operation_hash,
                client_operation_pricing=price_quote.as_dict() if key else None,
                # A Boost is offered only once the request is published.
                boost_eur_cents=0,
                kind=ParcelRequest.Kind.DELIVERY,
                status=ParcelRequest.Status.AWAITING_DEPOSIT,
                requires_approval=declaration.requires_approval,
                pickup_place=pickup_place,
                delivery_place=delivery_place,
                pickup_location=pickup_location,
                delivery_location=delivery_location,
                item_type=declaration.facts.category,
                description=data["description"],
                deadline_at=data["deadline_at"],
                target_traveler=data.get("target_traveler"),
                ready_window_start=data["ready_window_start"],
                ready_window_end=data["ready_window_end"],
                actual_weight_kg=weight_kg,
                length_cm=data.get("length_cm"),
                width_cm=data.get("width_cm"),
                height_cm=data.get("height_cm"),
                declared_value_eur_cents=declaration.facts.value_eur_cents,
                traveler_reward_eur_cents=price_quote.traveler_reward_eur_cents,
                title=data["title"],
                category=declaration.facts.category,
                products=declaration.snapshots,
                handling_notes=data.get("handling_notes", ""),
                fragile=data.get("fragile", False),
                description_is_accurate=data["description_is_accurate"],
                item_is_legal=data["item_is_legal"],
                no_prohibited_goods=data["no_prohibited_goods"],
                declared_value_is_accurate=data["declared_value_is_accurate"],
                customs_responsibilities_understood=data[
                    "customs_responsibilities_understood"
                ],
            )
            attach_product_proofs(
                parcel, data["products"], proof_prompts=declaration.proof_prompts
            )
            # The photo is attached in the same commit as the request it
            # belongs to. There is therefore no window in which a request
            # exists — published or awaiting its deposit — without the image
            # V1 requires, and no failed upload can leave one behind: a photo
            # that never stored never produced an id to send here.
            photo.parcel_id = parcel.parcelrequest_ptr_id
            photo.save(update_fields=["parcel"])

            try:
                deposit_order = ensure_posting_deposit_order(
                    delivery_request=parcel, price=price_quote
                )
            except FinanceError as exc:
                # Raised inside the create transaction on purpose: a payment
                # the sender cannot be charged means the request should not
                # exist either, and rolling both back is the honest outcome.
                raise _DepositRefused(exc) from exc
            if not parcel.requires_approval:
                # A request awaiting staff approval stays private and unannounced.
                redis_bus.publish_after_commit(
                    channels.PARCEL_CREATED,
                    {
                        "parcel_id": parcel.id,
                        "kind": parcel.kind,
                        "sender_id": request.user.id,
                        "currency": "EUR",
                        "status": parcel.status,
                    },
                    targets=[request.user.id],
                    actor_id=request.user.id,
                )

        return _posting_response(
            request, parcel, deposit_order, price_quote.as_dict(), status.HTTP_201_CREATED
        )


def may_read_parcel(user, parcel: ParcelRequest) -> bool:
    """A negotiation or deal stays readable after the request leaves discovery."""

    if not user.is_authenticated:
        return False
    if user.pk == parcel.sender_id:
        return True
    if parcel.status in (
        ParcelRequest.Status.PENDING_APPROVAL,
        ParcelRequest.Status.REJECTED,
    ) or (
        parcel.requires_approval
        and parcel.status == ParcelRequest.Status.AWAITING_DEPOSIT
    ):
        # A flagged request awaiting a staff decision stays private to its sender.
        return False
    if parcel.matches.filter(traveler_id=user.pk).exists():
        return True
    if Deal.objects.filter(delivery_request_id=parcel.pk, traveler_id=user.pk).exists():
        return True
    if parcel.requires_approval and parcel.status in (
        ParcelRequest.Status.EXPIRED,
        ParcelRequest.Status.CANCELLED,
    ):
        return False

    if parcel.target_traveler_id is not None:
        if parcel.target_traveler_id != user.pk:
            return False
        visible = DeliveryRequest.objects.filter(hidden_at__isnull=True)
    else:
        visible = listable_requests(at=timezone.now())
    return visible.filter(not_blocked_with(user.pk, "sender_id"), pk=parcel.pk).exists()


class ParcelDetailView(APIView):
    permission_classes = (IsAuthenticated, AccountNotLeavingToWrite)

    def get_permissions(self):
        if self.request.method == "PATCH":
            # Updating a parcel is posting to it again, so the same email
            # gate applies (L18A). Reads stay open.
            return [IsAuthenticated(), AccountNotLeavingToWrite(), EmailVerifiedToWrite()]
        return super().get_permissions()

    def get(self, request: Request, pk: int) -> Response:
        parcel = _request_or_404(pk)
        if not may_read_parcel(request.user, parcel):
            return Response(
                {"detail": "This request is not available."},
                status=status.HTTP_403_FORBIDDEN,
            )
        return Response(_serialize(parcel, request).data)

    def patch(self, request: Request, pk: int) -> Response:
        parcel = get_object_or_404(DeliveryRequest, pk=pk)
        # The sender check comes before validation so a stranger learns nothing
        # from the error messages of a body they may not send anyway.
        if parcel.sender_id != request.user.id:
            return _error(
                ParcelUpdateForbidden.code,
                "Only the sender can update this request.",
                status.HTTP_403_FORBIDDEN,
            )
        serializer = ParcelUpdateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        try:
            result = update_delivery_request(
                request_id=pk,
                actor_id=request.user.id,
                changes=serializer.validated_data,
            )
        except ParcelUpdateForbidden as exc:
            return _error(exc.code, str(exc), status.HTTP_403_FORBIDDEN)
        except ParcelUpdateHasDeal as exc:
            return Response(
                {"detail": str(exc), "code": exc.code},
                status=status.HTTP_409_CONFLICT,
            )
        except (ParcelRouteCountryChanged, ParcelRouteTooFar) as exc:
            return _error(exc.code, str(exc), status.HTTP_400_BAD_REQUEST)
        except ParcelNotUpdatable as exc:
            return Response(
                {
                    "code": exc.code,
                    "detail": str(exc),
                    "parcel_status": exc.parcel_status,
                },
                status=status.HTTP_409_CONFLICT,
            )
        payload = _serialize(_request_or_404(pk), request).data
        payload["withdrawn_proposals"] = result.withdrawn_proposals
        return Response(payload)


class ParcelCancelView(APIView):
    permission_classes = (IsAuthenticated,)

    def post(self, request: Request, pk: int) -> Response:
        get_object_or_404(ParcelRequest.objects.only("pk"), pk=pk)
        try:
            result = cancel_delivery_request(request_id=pk, actor_id=request.user.id)
        except ParcelCancellationForbidden as exc:
            return Response({"detail": str(exc)}, status=status.HTTP_403_FORBIDDEN)
        except ParcelHasDeal as exc:
            return Response(
                {"detail": str(exc), "code": exc.code},
                status=status.HTTP_409_CONFLICT,
            )
        except ParcelNotCancellable as exc:
            return Response(
                {
                    "code": exc.code,
                    "detail": str(exc),
                    "parcel_status": exc.parcel_status,
                },
                status=status.HTTP_409_CONFLICT,
            )
        return Response(_serialize(_request_or_404(result.parcel_id), request).data)


class ParcelTravelerAlertsView(APIView):
    """`PUT /api/parcels/<id>/traveler-alerts`: "tell me if someone fits"."""

    permission_classes = (IsAuthenticated,)

    def put(self, request: Request, pk: int) -> Response:
        body = TravelerAlertsSerializer(data=request.data)
        body.is_valid(raise_exception=True)
        on = body.validated_data["on"]
        if not DeliveryRequest.objects.filter(pk=pk, sender=request.user).update(
            traveler_alerts=on
        ):
            raise Http404
        return Response({"traveler_alerts": on})


class ParcelItemPhotoStageView(APIView):
    """Upload the required item photo *before* the request exists.

    V1 requires every delivery request to carry a photograph of the actual
    thing being sent, and the order of operations is what makes that rule
    safe rather than merely stated. Creating the request first and uploading
    afterwards leaves a live, discoverable request with no photo every time
    the second call fails — on a corridor whose senders are frequently on a
    poor connection, that is not a rare case. So the photo is stored first,
    and `POST /api/parcels/delivery/v1` consumes the id it returns.

    A staged row belongs to the uploader and to nothing else. It becomes part
    of a request only when a create call claims it, and it is never visible
    to anyone but its uploader until then.

    `idempotency_key` identifies the *file*, not the attempt: a phone that
    times out mid-upload retries with the same key and gets the row the first
    attempt may already have written, instead of leaving an orphan object in
    the bucket for every dropped connection.
    """

    permission_classes = (IsAuthenticated, AccountNotLeavingToWrite)
    parser_classes = (MultiPartParser,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "media_upload"

    def post(self, request: Request) -> Response:
        key_value = str(request.data.get("idempotency_key") or "").strip()[:64]
        if key_value:
            existing = ParcelMedia.objects.filter(
                uploaded_by=request.user, idempotency_key=key_value
            ).first()
            if existing is not None:
                return Response(
                    ParcelMediaSerializer(existing).data, status=status.HTTP_200_OK
                )

        try:
            body = _read_image_upload(request)
            key_prefix = f"parcels/staged/{request.user.pk}"
            bucket, object_key = _store_image(key_prefix=key_prefix, body=body)
        except _RejectedUpload as rejected:
            return rejected.response
        small_object_key = _store_small_copy(key_prefix=key_prefix, body=body)

        try:
            media = ParcelMedia.objects.create(
                parcel=None,
                uploaded_by=request.user,
                purpose=ParcelMedia.Purpose.ITEM_PHOTO,
                idempotency_key=key_value,
                bucket=bucket,
                object_key=object_key,
                small_object_key=small_object_key,
                content_type="image/jpeg",
                bytes=len(body),
            )
        except IntegrityError:
            # Two retries raced. The first one's row is the answer, and no row
            # names what this attempt stored.
            _delete_stored(bucket, object_key, small_object_key)
            media = ParcelMedia.objects.filter(
                uploaded_by=request.user, idempotency_key=key_value
            ).first()
            if media is None:
                raise
            return Response(
                ParcelMediaSerializer(media).data, status=status.HTTP_200_OK
            )
        return Response(
            ParcelMediaSerializer(media).data, status=status.HTTP_201_CREATED
        )


class ParcelMediaUploadView(APIView):
    """Attach a further photo to a request that already exists.

    The item photo does not come through here — it is staged before creation
    and consumed by it. Anything added afterwards is an extra, recorded as
    `attachment` so nothing can mistake it for the required one.
    """

    permission_classes = (IsAuthenticated, AccountNotLeavingToWrite)
    parser_classes = (MultiPartParser,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "media_upload"

    def post(self, request: Request, pk: int) -> Response:
        parcel = get_object_or_404(ParcelRequest, pk=pk)
        if parcel.sender_id != request.user.id:
            return _error(
                "not_authorized",
                "Only the sender can attach photos.",
                status.HTTP_403_FORBIDDEN,
            )
        try:
            body = _read_image_upload(request)
            bucket, object_key = _store_image(key_prefix=f"parcels/{parcel.id}", body=body)
        except _RejectedUpload as rejected:
            return rejected.response

        media = ParcelMedia.objects.create(
            parcel=parcel,
            uploaded_by=request.user,
            purpose=ParcelMedia.Purpose.ATTACHMENT,
            bucket=bucket,
            object_key=object_key,
            content_type="image/jpeg",
            bytes=len(body),
        )
        return Response(
            ParcelMediaSerializer(media).data, status=status.HTTP_201_CREATED
        )


class ParcelMediaUrlView(APIView):
    """Issue a short-lived signed URL for one parcel photo.

    ``?size=small`` answers the copy lists draw, or the photo when it has none.

    The bucket is private and the object key is never serialized, so this is
    the only route from an authorised caller to the bytes. Minutes, not
    hours: a link pasted into a support chat should stop working long before
    the conversation is over.
    """

    permission_classes = (IsAuthenticated,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "media_read"

    def get(self, request: Request, pk: int, media_id: int) -> Response:
        parcel = get_object_or_404(ParcelRequest, pk=pk)
        if not may_read_parcel(request.user, parcel):
            return _error(
                "not_authorized",
                "This parcel photo belongs to someone else's request.",
                status.HTTP_403_FORBIDDEN,
            )
        from apps.core.case_retention import delivery_media_expired

        media = get_object_or_404(ParcelMedia, pk=media_id, parcel_id=parcel.pk)
        if delivery_media_expired(parcel=parcel):
            return _error("media_expired", "This photo has expired.", status.HTTP_410_GONE)
        ttl = int(getattr(settings, "PARCEL_MEDIA_URL_TTL_SECONDS", 300) or 300)
        small = request.query_params.get("size") == "small" and media.small_object_key
        try:
            # Parcel media lives in the bucket Django's own credential owns,
            # so the generic client is the right one. The KYC bucket is the
            # only store that needs a different key, and nothing here can
            # reach it: item photos are written to `storage_for("parcel")`.
            url = s3_client().generate_presigned_url(
                "get_object",
                Params={
                    "Bucket": media.bucket,
                    "Key": small or media.object_key,
                    "ResponseContentDisposition": "inline",
                },
                ExpiresIn=ttl,
            )
        except Exception:
            logger.exception(
                "parcel media presign failed",
                extra={"parcel_id": parcel.pk, "parcel_media_id": media.pk},
            )
            return _error(
                "parcel_photo_storage_unavailable",
                "Photo storage is temporarily unavailable.",
                status.HTTP_503_SERVICE_UNAVAILABLE,
            )
        response = Response({"url": url, "expires_in": ttl})
        response["Cache-Control"] = "no-store"
        response["Referrer-Policy"] = "no-referrer"
        return response
