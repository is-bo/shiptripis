import logging
from collections.abc import Callable

import jwt
from django.db import transaction
from django.utils import timezone
from rest_framework import status
from rest_framework.parsers import MultiPartParser
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView
from rest_framework.exceptions import AuthenticationFailed, ValidationError
from rest_framework_simplejwt.settings import api_settings as jwt_settings
from rest_framework_simplejwt.state import token_backend
from rest_framework_simplejwt.tokens import RefreshToken

from apps.core import stored_photos
from apps.core.throttles import (
    LoginAccountThrottle,
    ResetAccountThrottle,
    ResetEmailThrottle,
)
from apps.notifications.models import OutboundMessage
from apps.notifications.outbox import cancel_message, enqueue_secret_message

from . import deletion, photos, terms
from .email_challenge import challenge_response, confirm_email_code
from .permissions import AccountNotLeavingToWrite, TermsAcceptedToWrite
from .authentication import MemberJWTAuthentication
from .apple import AppleAuthError, AppleAuthUnavailable, verify_identity_token
from .google import GoogleAuthError, GoogleAuthUnavailable, verify_id_token
from .models import EmailVerificationCode, OAuthIdentity, PasswordResetCode, User
from .sessions import (
    SignInInterrupted,
    StaffMemberSignInRefused,
    end_session,
    start_session,
    write_password,
)
from .serializers import (
    AccountDeletionSerializer,
    AppleSignInSerializer,
    GoogleSignInSerializer,
    MeSerializer,
    MeUpdateSerializer,
    PasswordResetConfirmSerializer,
    PasswordResetRequestSerializer,
    SignInSerializer,
    SignUpSerializer,
    TermsAcceptSerializer,
    VerifyEmailSerializer,
)
from .social import SocialSignInRefused, sign_in_with_identity

logger = logging.getLogger(__name__)

#: The answer to a provider sign-in that cannot be checked right now (503):
#: the provider is not configured on this server, or could not be reached.
GOOGLE_SIGN_IN_UNAVAILABLE = "google_sign_in_unavailable"
APPLE_SIGN_IN_UNAVAILABLE = "apple_sign_in_unavailable"
#: Every sign-in of the account ended twice while this one was being issued.
SIGN_IN_INTERRUPTED = "sign_in_interrupted"
#: A staff account came to the member app with Google or Apple (403); a
#: password is answered as a wrong one (`SignInSerializer`).
STAFF_ACCOUNT = "staff_account"
#: A sign-out whose refresh token this server cannot verify as its own (400).
SIGN_OUT_PROOF_INVALID = "sign_out_proof_invalid"


def _tokens_for_user(user: User) -> dict[str, str]:
    refresh = RefreshToken.for_user(user)
    refresh["role"] = user.role
    # The sign-in these tokens belong to. Refresh rotation and the access
    # tokens copy it, so every token of the sign-in ends when it ends.
    refresh["sid"] = start_session(user).pk.hex
    return {"access": str(refresh.access_token), "refresh": str(refresh)}


#: How many times a sign-in checks its credentials. A second check happens
#: only when every sign-in of the account ended between the first check and
#: the issue (`SignInInterrupted`); a third would need another end in that
#: same instant.
_SIGN_IN_CHECKS = 2


def _sign_in(identify: Callable[[], User | Response]) -> Response:
    """Sign in the account whose credentials ``identify`` checks.

    A password reset, a Google claim or a deletion that commits between the
    check and the issue refuses the issue (`start_session`). The credentials
    are then checked again against the account as it is now: an old password
    no longer passes, and a provider identity that still owns the account
    does. ``identify`` raises its own refusal.
    """

    for _ in range(_SIGN_IN_CHECKS):
        user = identify()
        if isinstance(user, Response):
            return user
        try:
            tokens = _tokens_for_user(user)
        except SignInInterrupted:
            continue
        except StaffMemberSignInRefused:
            return Response(
                {
                    "code": STAFF_ACCOUNT,
                    "detail": "Staff accounts sign in to the Wassla console, "
                    "not the app.",
                },
                status=status.HTTP_403_FORBIDDEN,
            )
        return Response({"user": MeSerializer(user).data, **tokens})
    return Response(
        {
            "code": SIGN_IN_INTERRUPTED,
            "detail": "The account changed during sign-in. Try again.",
        },
        status=status.HTTP_409_CONFLICT,
    )


def _send_verify_email(user: User) -> None:
    """Issue a signup OTP and arm its PostgreSQL-backed email obligation."""
    code_row, code = EmailVerificationCode.issue(user)
    enqueue_secret_message(
        kind=OutboundMessage.Kind.EMAIL_VERIFICATION,
        key=f"email_verification:{code_row.pk}",
        to_email=user.email,
        recipient_user_id=user.pk,
        secret=code,
        secret_expires_at=code_row.expires_at,
    )


class SignUpView(APIView):
    permission_classes = (AllowAny,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "registration"

    @transaction.atomic
    def post(self, request: Request) -> Response:
        s = SignUpSerializer(data=request.data)
        s.is_valid(raise_exception=True)
        user = s.save()
        _send_verify_email(user)
        return Response(
            {"user": MeSerializer(user).data, **_tokens_for_user(user)},
            status=status.HTTP_201_CREATED,
        )


class SignInView(APIView):
    permission_classes = (AllowAny,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "login"

    def post(self, request: Request) -> Response:
        def identify() -> User | Response:
            s = SignInSerializer(data=request.data, context={"request": request})
            throttle = LoginAccountThrottle()
            if not s.is_valid():
                if not throttle.allow_request(request, self):
                    return challenge_response(request)
                raise ValidationError(s.errors)
            user = s.validated_data["user"]
            code = s.validated_data.get("email_code")
            if code or throttle.at_limit(request, self):
                with transaction.atomic():
                    current = User.objects.select_for_update().get(pk=user.pk)
                    if (
                        current.session_epoch != user.session_epoch
                        or current.email != user.email or current.is_staff
                        or not current.is_active or current.is_banned
                        or not confirm_email_code(current, code)
                    ):
                        return challenge_response(request)
            return user

        return _sign_in(identify)


class _AccessIfValid(MemberJWTAuthentication):
    """The access token while it is valid; an expired or refused one is no
    answer rather than a 401, so the refresh token can prove the sign-in."""

    def authenticate(self, request):
        try:
            return super().authenticate(request)
        except AuthenticationFailed:
            return None


def _signed_claims(token: str) -> dict | None:
    """The claims of ``token`` if this server signed it, whatever its age.

    SimpleJWT's own decode refuses an expired token, rightly for everything a
    token grants. Proving which sign-in to end grants nothing, so only the
    signature counts here (`_proven_sign_in`): neither the expiry nor an
    issue time a few seconds ahead of this server's clock.
    """

    try:
        return jwt.decode(
            token,
            token_backend.get_verifying_key(token),
            algorithms=[token_backend.algorithm],
            audience=token_backend.audience,
            issuer=token_backend.issuer,
            options={
                "verify_aud": token_backend.audience is not None,
                "verify_exp": False,
                "verify_iat": False,
            },
        )
    except jwt.PyJWTError:
        return None


def _proven_sign_in(request: Request) -> tuple[int, str | None] | None:
    """The account id and sign-in (``sid``) that ``request`` proves, if any.

    A valid access token proves its own sign-in, whatever refresh token comes
    with it: a concurrent refresh may have rotated the one the phone captured,
    and a refresh token of another account must not be touched. Without one,
    a refresh token proves its sign-in when this server signed it, even if a
    refresh already rotated it or it has expired: it still names the same
    sign-in, and all that it can do here is end it.
    """

    if request.user.is_authenticated:
        return request.user.pk, request.auth.get("sid")
    data = request.data if isinstance(request.data, dict) else {}
    token = data.get("refresh")
    if not isinstance(token, str) or not token:
        return None
    claims = _signed_claims(token)
    if claims is None or (
        claims.get(jwt_settings.TOKEN_TYPE_CLAIM) != RefreshToken.token_type
    ):
        return None
    return claims.get(jwt_settings.USER_ID_CLAIM), claims.get("sid")


class SignOutView(APIView):
    """End the sign-in the request proves, and every phone it registered.

    205 whenever a token this server signed proves the sign-in, whatever else
    is true of it: live, already ended, expired, rotated, or of an account
    that no longer exists. After a 205 the sign-in is ended and its devices
    are off; a repeat writes nothing. 400 `sign_out_proof_invalid` when no
    token can be verified as ours. The phone's session core relies on exactly
    these two answers to stop resending a sign-out (S1).
    """

    authentication_classes = (_AccessIfValid,)
    permission_classes = (AllowAny,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "sign_out"

    def post(self, request: Request) -> Response:
        proven = _proven_sign_in(request)
        if proven is None:
            return Response(
                {
                    "code": SIGN_OUT_PROOF_INVALID,
                    "detail": "No access or refresh token of this server.",
                },
                status=status.HTTP_400_BAD_REQUEST,
            )
        user_id, session_id = proven
        user = User.objects.filter(pk=user_id).first()
        # A deleted account's sign-ins ended with it.
        if user is not None:
            end_session(user, session_id)
        return Response(status=status.HTTP_205_RESET_CONTENT)


def _social_sign_in(*, provider: str, claims: dict, name, data: dict) -> Response:
    """Sign a verified provider identity in through the one rule (`social.py`)."""

    def identify() -> User:
        return sign_in_with_identity(
            provider=provider,
            subject=claims.get("sub"),
            email=claims.get("email"),
            email_verified=claims.get("email_verified"),
            name=name,
            data=data,
        )

    try:
        return _sign_in(identify)
    except SocialSignInRefused as exc:
        return Response(exc.payload, status=exc.status)


class GoogleSignInView(APIView):
    permission_classes = (AllowAny,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "google_signin"

    def post(self, request: Request) -> Response:
        s = GoogleSignInSerializer(data=request.data)
        s.is_valid(raise_exception=True)

        try:
            claims = verify_id_token(s.validated_data["id_token"])
        except GoogleAuthError as exc:
            # Fixed text only (google.py): which check refused, never the token.
            logger.warning("Google sign-in refused: %s", exc)
            return Response(
                {"detail": str(exc)}, status=status.HTTP_401_UNAUTHORIZED
            )
        except GoogleAuthUnavailable as exc:
            # Not configured, or Google could not be reached: the token was
            # never judged, so this is not a rejected credential.
            return Response(
                {"code": GOOGLE_SIGN_IN_UNAVAILABLE, "detail": str(exc)},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )
        return _social_sign_in(
            provider=OAuthIdentity.Provider.GOOGLE,
            claims=claims,
            name=claims.get("name"),
            data=s.validated_data,
        )


class AppleSignInView(APIView):
    """`POST /api/auth/oauth/apple`: Sign in with Apple from the iOS app."""

    permission_classes = (AllowAny,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "apple_signin"

    def post(self, request: Request) -> Response:
        s = AppleSignInSerializer(data=request.data)
        s.is_valid(raise_exception=True)

        try:
            claims = verify_identity_token(
                s.validated_data["identity_token"], raw_nonce=s.validated_data["nonce"]
            )
        except AppleAuthError as exc:
            return Response(
                {"detail": str(exc)}, status=status.HTTP_401_UNAUTHORIZED
            )
        except AppleAuthUnavailable as exc:
            return Response(
                {"code": APPLE_SIGN_IN_UNAVAILABLE, "detail": str(exc)},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )
        return _social_sign_in(
            provider=OAuthIdentity.Provider.APPLE,
            claims=claims,
            name=s.validated_data["full_name"],
            data=s.validated_data,
        )


def _lock_reset_member(email: str) -> User | None:
    # Serialize both reset steps with promotion, before issuing or checking any code.
    return (
        User.objects.select_for_update(no_key=True)
        .filter(email__iexact=email.lower().strip(), is_staff=False)
        .first()
    )


class PasswordResetRequestView(APIView):
    """Always returns 202, even if email is unknown — prevents account enumeration."""

    permission_classes = (AllowAny,)
    throttle_classes = (ScopedRateThrottle, ResetEmailThrottle)
    throttle_scope = "password_reset"

    @transaction.atomic
    def post(self, request: Request) -> Response:
        s = PasswordResetRequestSerializer(data=request.data)
        s.is_valid(raise_exception=True)
        user = _lock_reset_member(s.validated_data["email"])
        if user is not None:
            code_row, plaintext = PasswordResetCode.issue(user)
            enqueue_secret_message(
                kind=OutboundMessage.Kind.PASSWORD_RESET,
                key=f"password_reset:{code_row.pk}",
                to_email=user.email,
                recipient_user_id=user.pk,
                secret=plaintext,
                secret_expires_at=code_row.expires_at,
            )
        return Response(status=status.HTTP_202_ACCEPTED)


class PasswordResetConfirmView(APIView):
    permission_classes = (AllowAny,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "password_reset"

    def post(self, request: Request) -> Response:
        s = PasswordResetConfirmSerializer(data=request.data)
        throttle = ResetAccountThrottle()
        if s.is_valid():
            result = self._confirm(s, throttle)
            if result is not None:
                return result
        # Commit each failed guess before returning a refusal.
        if not throttle.allow_request(request, self) or ResetEmailThrottle().at_limit(request, self):
            return challenge_response(request)
        raise ValidationError(s.errors or {"detail": "Invalid code."})

    def _confirm(self, s: PasswordResetConfirmSerializer, throttle) -> Response | None:
        code = s.validated_data["code"]
        new_password = s.validated_data["new_password"]

        with transaction.atomic():
            user = _lock_reset_member(s.validated_data["email"])
            if user is None:
                return None

            active = user.password_reset_codes.order_by("-created_at", "-pk").first()
            extra = s.validated_data.get("email_code")
            challenge = bool(extra) or throttle.at_limit(self.request, self)
            if active is None or not active.verify(code, consume=not challenge):
                return None
            if challenge:
                if not confirm_email_code(user, extra, reset=active):
                    return challenge_response(self.request)
                active.used_at = timezone.now()
                active.save(update_fields=("used_at",))

            # The code went to the address, so this proves the email (L18A,
            # item 5): the new password, the end of every older session and
            # the confirmed flag land together.
            write_password(user, new_password)
            user.is_email_verified = True
            user.save(update_fields=("is_email_verified",))
            from apps.notifications.outbox import enqueue_message

            enqueue_message(
                kind=OutboundMessage.Kind.SECURITY_EVENT,
                key=f"security_event:password_reset:{active.pk}",
                to_email=user.email,
                recipient_user_id=user.pk,
                context={"event": "password_reset_completed"},
            )
        return Response(status=status.HTTP_204_NO_CONTENT)


class VerifyEmailView(APIView):
    """Confirm a signup email with the 6-digit OTP → is_email_verified=True.

    Every success consumes the latest active code, even on a verified account.
    """

    permission_classes = (AllowAny,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "email_verify"

    @transaction.atomic
    def post(self, request: Request) -> Response:
        s = VerifyEmailSerializer(data=request.data)
        s.is_valid(raise_exception=True)
        email = s.validated_data["email"].lower().strip()
        code = s.validated_data["code"]

        user = User.objects.select_for_update(no_key=True).filter(email__iexact=email).first()
        active = user and user.email_verification_codes.order_by("-created_at", "-pk").first()
        if active is None or not active.verify(code):
            return Response(
                {"detail": "Invalid code."}, status=status.HTTP_400_BAD_REQUEST
            )
        if not user.is_email_verified:
            user.is_email_verified = True
            user.save(update_fields=("is_email_verified",))
        return Response(status=status.HTTP_204_NO_CONTENT)


class ResendVerifyEmailView(APIView):
    """Send the signed-in member a fresh email verification code (L18A).

    The sign-up code expires and has an attempt cap, and creating a delivery
    request needs a verified email, so a member must be able to ask again. The
    answer is always 204: a verified account is sent nothing; otherwise every
    unused code is retired (its pending email withdrawn) and a new one goes out
    through the same outbox path as sign-up. The member row is locked so two
    taps cannot leave two live codes.
    """

    permission_classes = (IsAuthenticated,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "email_verify_resend"

    def post(self, request: Request) -> Response:
        with transaction.atomic():
            user = User.objects.select_for_update().get(pk=request.user.pk)
            if user.is_email_verified:
                return Response(status=status.HTTP_204_NO_CONTENT)
            unused = list(
                user.email_verification_codes.filter(
                    used_at__isnull=True
                ).values_list("pk", flat=True)
            )
            if unused:
                EmailVerificationCode.objects.filter(pk__in=unused).update(
                    used_at=timezone.now()
                )
                for code_id in unused:
                    cancel_message(
                        key=f"email_verification:{code_id}",
                        reason="superseded by a new verification code",
                    )
            _send_verify_email(user)
        return Response(status=status.HTTP_204_NO_CONTENT)


class MeView(APIView):
    permission_classes = (IsAuthenticated, AccountNotLeavingToWrite)

    def get(self, request: Request) -> Response:
        return Response(MeSerializer(request.user).data)

    def patch(self, request: Request) -> Response:
        serializer = MeUpdateSerializer(
            request.user,
            data=request.data,
            partial=True,
        )
        serializer.is_valid(raise_exception=True)
        serializer.save()
        return Response(MeSerializer(request.user).data)


class MePhotoView(APIView):
    """PUT    /api/me/photo — add or replace the member's photo (multipart, `photo`).
    DELETE /api/me/photo — remove it, or dismiss a "removed by Wassla" notice.

    The rule is `apps.accounts.photos`. PUT answers the member's own photo
    block (`GET /api/me` `photo`), takes the media-upload throttle and reads
    the body in memory only (`stored_photos.PhotoUploadHandler`); DELETE answers 204,
    also when there was nothing to remove, and is never throttled: a member can
    always take their photo down.
    """

    permission_classes = (IsAuthenticated, AccountNotLeavingToWrite, TermsAcceptedToWrite)
    parser_classes = (MultiPartParser,)

    def get_throttles(self):
        if self.request.method == "PUT":
            self.throttle_scope = "media_upload"
            return [ScopedRateThrottle()]
        if self.request.method == "DELETE":
            return []
        return super().get_throttles()

    def put(self, request: Request) -> Response:
        request.upload_handlers = [stored_photos.PhotoUploadHandler(request)]
        try:
            photo = photos.replace_photo(
                request.user,
                request.FILES.get("photo"),
                version=request.query_params.get("version") or None,
            )
        except stored_photos.PhotoRefused as exc:
            return Response(exc.payload, status=exc.status)
        return Response(photos.own_view(photo))

    def delete(self, request: Request) -> Response:
        try:
            photos.remove_own_photo(
                request.user, version=request.query_params.get("version") or None
            )
        except stored_photos.PhotoRefused as exc:
            return Response(exc.payload, status=exc.status)
        return Response(status=status.HTTP_204_NO_CONTENT)


class TermsAcceptView(APIView):
    """POST /api/me/terms — "I am 18 or older and accept the Terms" (`apps.accounts.terms`).

    Answers the member payload, `terms_accepted` now true. A repeat is a no-op.
    """

    permission_classes = (IsAuthenticated,)

    def post(self, request: Request) -> Response:
        TermsAcceptSerializer(data=request.data).is_valid(raise_exception=True)
        terms.accept_for_member(request.user)
        return Response(MeSerializer(request.user).data)


class AccountDeletionView(APIView):
    """GET  /api/me/deletion — what stands before deleting the account.
    POST /api/me/deletion — delete it (`apps.accounts.deletion`).

    POST answers 204 once the account is deleted: every session has ended, so
    the app signs out locally. The password is checked, so the endpoint takes
    the sign-in throttle.
    """

    permission_classes = (IsAuthenticated,)

    def get_throttles(self):
        if self.request.method == "POST":
            self.throttle_scope = "login"
            return [ScopedRateThrottle()]
        return super().get_throttles()

    def get(self, request: Request) -> Response:
        result = deletion.check(request.user)
        open_request = result.request
        return Response(
            {
                "blockers": list(result.blockers),
                "password_required": result.password_required,
                "apple_authorization_required": result.apple_authorization_required,
                "google_authorization_required": result.google_authorization_required,
                "request": (
                    {
                        "reference": open_request.reference,
                        "requested_at": open_request.created_at.isoformat(),
                        "blockers": open_request.blockers,
                    }
                    if open_request is not None
                    else None
                ),
            }
        )

    def post(self, request: Request) -> Response:
        serializer = AccountDeletionSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        try:
            erased = deletion.delete_account(request.user, **serializer.validated_data)
        except deletion.AccountDeletionRefused as exc:
            return Response(exc.payload, status=exc.status)
        if erased:
            return Response(status=status.HTTP_204_NO_CONTENT)
        request.user.refresh_from_db()
        return Response(self.get(request).data, status=status.HTTP_202_ACCEPTED)
