import sentry_sdk
from sentry_sdk.integrations.django import DjangoIntegration

from config.sentry import scrub_event

from .base import *  # noqa: F401,F403
from .base import env

import ipaddress
import logging
import os
from urllib.parse import urlparse

SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
SECURE_SSL_REDIRECT = True
SESSION_COOKIE_SECURE = True
CSRF_COOKIE_SECURE = True
SECURE_HSTS_SECONDS = 60 * 60 * 24 * 30
SECURE_HSTS_INCLUDE_SUBDOMAINS = True
SECURE_HSTS_PRELOAD = True
SECURE_CONTENT_TYPE_NOSNIFF = True
SECURE_REFERRER_POLICY = "strict-origin-when-cross-origin"
X_FRAME_OPTIONS = "DENY"
SESSION_COOKIE_HTTPONLY = True
SESSION_COOKIE_SAMESITE = "Lax"
CSRF_COOKIE_SAMESITE = "Lax"
SECURE_CROSS_ORIGIN_OPENER_POLICY = "same-origin"
CORS_ALLOW_ALL_ORIGINS = False


def _require_explicit(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        raise RuntimeError(f"{name} must be set in production.")
    return value


def _valid_allowed_host(value: str) -> bool:
    """Accept an explicit DNS name or IP, never a URL/port/wildcard."""

    candidate = value.strip()
    if not candidate or candidate == "*" or candidate.startswith("."):
        return False
    if candidate.startswith("[") and candidate.endswith("]"):
        try:
            ipaddress.IPv6Address(candidate[1:-1])
            return True
        except ipaddress.AddressValueError:
            return False
    if "[" in candidate or "]" in candidate:
        return False
    try:
        ipaddress.ip_address(candidate)
        return True
    except ValueError:
        pass
    dns_name = candidate.rstrip(".")
    if not dns_name or len(dns_name) > 253:
        return False
    labels = dns_name.split(".")
    return all(
        1 <= len(label) <= 63
        and label[0].isalnum()
        and label[-1].isalnum()
        and all(character.isalnum() or character == "-" for character in label)
        for label in labels
    )


def _is_https_origin(value: str) -> bool:
    """Validate a credential-free HTTPS origin, with no URL path or query."""

    parsed = urlparse(value)
    try:
        parsed.port
    except ValueError:
        return False
    return bool(
        parsed.scheme == "https"
        and parsed.hostname
        and parsed.username is None
        and parsed.password is None
        and parsed.path in ("", "/")
        and not parsed.params
        and not parsed.query
        and not parsed.fragment
    )

if DEBUG:  # noqa: F405
    raise RuntimeError("DJANGO_DEBUG must be false in production.")
# Spec 19.1: staff two-step sign-in cannot be switched off in production.
if not ADMIN_TWO_STEP_REQUIRED:  # noqa: F405
    raise RuntimeError("ADMIN_TWO_STEP_REQUIRED must be true in production.")
if SHIPTRIP_ENVIRONMENT != "production":  # noqa: F405
    raise RuntimeError("SHIPTRIP_ENVIRONMENT must equal 'production'.")
if len(SECRET_KEY) < 32 or SECRET_KEY.startswith("insecure-"):  # noqa: F405
    raise RuntimeError("DJANGO_SECRET_KEY must be a strong production secret.")
if not ALLOWED_HOSTS or any(not _valid_allowed_host(host) for host in ALLOWED_HOSTS):  # noqa: F405
    raise RuntimeError(
        "DJANGO_ALLOWED_HOSTS must contain only explicit hostnames or IP addresses."
    )
if len(SIMPLE_JWT["SIGNING_KEY"]) < 32:  # noqa: F405
    raise RuntimeError("JWT_HS256_SECRET must be at least 32 characters.")
if SIMPLE_JWT["SIGNING_KEY"] == SECRET_KEY:  # noqa: F405
    raise RuntimeError("JWT_HS256_SECRET must differ from DJANGO_SECRET_KEY.")

# Fail closed on deployment-only infrastructure.  Provider credentials stay
# optional until the corresponding provider is enabled in BusinessSettings.
for _required in (
    "DJANGO_SECRET_KEY",
    "JWT_HS256_SECRET",
    "POSTGRES_DB",
    "POSTGRES_USER",
    "POSTGRES_PASSWORD",
    "POSTGRES_HOST",
    "S3_ENDPOINT_URL",
    "S3_ACCESS_KEY",
    "S3_SECRET_KEY",
    "REDIS_URL",
    "TRANSACTIONAL_EMAIL_SECRET",
):
    _require_explicit(_required)

# Sign in with Apple may be switched on only together with what revoking it at
# account deletion needs (App Store 5.1.1(v)); otherwise an Apple member could
# never delete their account.
if APPLE_SIGN_IN_CLIENT_IDS and not (  # noqa: F405
    APPLE_TEAM_ID and APPLE_SIGN_IN_KEY_ID and APPLE_SIGN_IN_PRIVATE_KEY  # noqa: F405
):
    raise RuntimeError(
        "APPLE_SIGN_IN_CLIENT_IDS needs APPLE_TEAM_ID, APPLE_SIGN_IN_KEY_ID and "
        "APPLE_SIGN_IN_PRIVATE_KEY in production."
    )

if len(TRANSACTIONAL_EMAIL_SECRET) < 32:  # noqa: F405
    raise RuntimeError("TRANSACTIONAL_EMAIL_SECRET must be at least 32 characters.")
if TRANSACTIONAL_EMAIL_SECRET in (SECRET_KEY, SIMPLE_JWT["SIGNING_KEY"]):  # noqa: F405
    raise RuntimeError(
        "TRANSACTIONAL_EMAIL_SECRET must differ from Django and JWT secrets."
    )

_storage_url = urlparse(S3_ENDPOINT_URL)  # noqa: F405
try:
    _storage_url.port
except ValueError as exc:
    raise RuntimeError("S3_ENDPOINT_URL has an invalid port.") from exc
if (
    _storage_url.scheme != "https"
    or not _storage_url.hostname
    or _storage_url.username is not None
    or _storage_url.password is not None
    or bool(_storage_url.params)
    or bool(_storage_url.query)
    or bool(_storage_url.fragment)
):
    raise RuntimeError("S3_ENDPOINT_URL must be an https URL in production.")

_redis_url = urlparse(REDIS_URL)  # noqa: F405
try:
    _redis_url.port
except ValueError as exc:
    raise RuntimeError("REDIS_URL has an invalid port.") from exc
if _redis_url.scheme not in {"redis", "rediss"} or not _redis_url.hostname:
    raise RuntimeError("REDIS_URL must be a redis:// or rediss:// URL.")

for _origin_name, _origins in (
    ("CORS_ALLOWED_ORIGINS", CORS_ALLOWED_ORIGINS),  # noqa: F405
    ("CSRF_TRUSTED_ORIGINS", CSRF_TRUSTED_ORIGINS),  # noqa: F405
):
    if "*" in _origins or any("*" in origin for origin in _origins):
        raise RuntimeError(f"{_origin_name} must not contain wildcard origins.")
    for _origin in _origins:
        if not _is_https_origin(_origin):
            raise RuntimeError(f"{_origin_name} entries must be https origins.")

# DRF throttles must share counters across Gunicorn workers and application
# containers. Development/test keep the dependency-free locmem backend; the
# production profile always uses the required Redis deployment.
CACHES["default"] = {  # noqa: F405
    "BACKEND": "django.core.cache.backends.redis.RedisCache",
    "LOCATION": REDIS_URL,  # noqa: F405
    "KEY_PREFIX": "shiptrip",
    "OPTIONS": {"socket_connect_timeout": 1, "socket_timeout": 1},
}
# K1 keeps one Redis topology for the combined deployment. Route results are
# disposable and their provider already degrades cleanly on cache errors, but
# sharing them across workers/replicas avoids a hidden second Redis dependency.
if ROUTE_PROVIDER_CACHE_URL and ROUTE_PROVIDER_CACHE_URL != REDIS_URL:  # noqa: F405
    raise RuntimeError("ROUTE_PROVIDER_CACHE_URL must match REDIS_URL in production.")
CACHES["routing"] = {  # noqa: F405
    "BACKEND": "django.core.cache.backends.redis.RedisCache",
    "LOCATION": REDIS_URL,  # noqa: F405
    "KEY_PREFIX": "shiptrip-routing",
    "OPTIONS": {"socket_connect_timeout": 1, "socket_timeout": 1},
}
# In the worker's own memory, never in Redis: anyone can search without an
# account, and here a flood of odd searches only pushes out older answers.
CACHES["catalogue"] = {  # noqa: F405
    "BACKEND": "django.core.cache.backends.locmem.LocMemCache",
    "LOCATION": "shiptrip-catalogue",
    "OPTIONS": {"MAX_ENTRIES": 500},
}

if dsn := env.str("SENTRY_DSN", default=""):
    sentry_sdk.init(
        dsn=dsn,
        integrations=[DjangoIntegration()],
        traces_sample_rate=0.1,
        send_default_pii=False,
        before_send=scrub_event,
        max_request_body_size="never",
        include_local_variables=False,
        environment=SHIPTRIP_ENVIRONMENT,  # noqa: F405
        release=None if RELEASE_ID == "unknown" else RELEASE_ID,  # noqa: F405
    )

# mTLS is the normal production transport. A deployment can explicitly opt into
# a strong bearer token when gRPC is reachable only privately (the VPS container
# binds it to loopback); this exception fails closed unless both safeguards are set.
if GRPC_AUTH_MODE == "bearer":  # noqa: F405
    if not env.bool("GRPC_ALLOW_PRIVATE_BEARER", default=False):  # noqa: F405
        raise RuntimeError(
            "Production bearer gRPC requires GRPC_ALLOW_PRIVATE_BEARER=true."
        )
    if len(GRPC_BEARER_TOKEN) < 32:  # noqa: F405
        raise RuntimeError("GRPC_BEARER_TOKEN must be at least 32 characters.")
    if GRPC_BEARER_TOKEN in (SECRET_KEY, SIMPLE_JWT["SIGNING_KEY"]):  # noqa: F405
        raise RuntimeError("GRPC_BEARER_TOKEN must differ from Django and JWT secrets.")
elif GRPC_AUTH_MODE == "mtls":  # noqa: F405
    if not all((GRPC_TLS_CA_CERT, GRPC_TLS_SERVER_CERT, GRPC_TLS_SERVER_KEY)):  # noqa: F405
        raise RuntimeError(
            "mTLS requires GRPC_TLS_CA_CERT, GRPC_TLS_SERVER_CERT and "
            "GRPC_TLS_SERVER_KEY paths."
        )
else:
    raise RuntimeError(
        "GRPC_AUTH_MODE must be 'mtls' or the explicit private-network bearer mode."
    )

# --- V1 payments: production safety ---
# The mock rail must never be reachable in production. This is a boot-time
# refusal rather than a runtime check, so a deployment that sets the flag never
# starts and cannot take a single payment.
if PAYMENTS_ALLOW_MOCK_PROVIDER:  # noqa: F405
    raise RuntimeError(
        "PAYMENTS_ALLOW_MOCK_PROVIDER must be false in production; the mock "
        "payment provider is for tests and local development only."
    )
# A checkout cannot be created without a public base URL for the provider's
# success/failure redirects and its webhook endpoint. Fail at boot rather than
# at the first payment.
if not PAYMENTS_PUBLIC_BASE_URL:  # noqa: F405
    raise RuntimeError(
        "PAYMENTS_PUBLIC_BASE_URL must be set so providers can reach the "
        "webhook and redirect endpoints."
    )
if not _is_https_origin(PAYMENTS_PUBLIC_BASE_URL):  # noqa: F405
    raise RuntimeError("PAYMENTS_PUBLIC_BASE_URL must be an https:// origin.")
if PAYMENTS_PROVIDER_TIMEOUT_SECONDS <= 0:  # noqa: F405
    raise RuntimeError("PAYMENTS_PROVIDER_TIMEOUT_SECONDS must be greater than zero.")
if not 0 < PAYMENTS_PROVIDER_CONNECT_TIMEOUT_SECONDS <= 10:  # noqa: F405
    raise RuntimeError(
        "PAYMENTS_PROVIDER_CONNECT_TIMEOUT_SECONDS must be greater than zero and at most 10."
    )
if not 0 < PAYMENTS_PROVIDER_READ_TIMEOUT_SECONDS <= 30:  # noqa: F405
    raise RuntimeError(
        "PAYMENTS_PROVIDER_READ_TIMEOUT_SECONDS must be greater than zero and at most 30."
    )
# Credentials are optional at boot: a provider that is not configured is simply
# reported unavailable and its checkouts are refused. What is forbidden is a
# half-configured Stripe, where a checkout could be created without its card
# page key or without a secret to verify its webhook.
if len({bool(STRIPE_SECRET_KEY), bool(STRIPE_WEBHOOK_SECRET), bool(STRIPE_PUBLISHABLE_KEY)}) != 1:  # noqa: F405
    raise RuntimeError(
        "STRIPE_SECRET_KEY, STRIPE_WEBHOOK_SECRET and STRIPE_PUBLISHABLE_KEY "
        "must be set together."
    )

# --- V1 payouts: Stripe Connect onboarding (H2) ---
# With STRIPE_CONNECT_ENABLED false this asserts only the two rules that hold
# unconditionally — the country ceiling and the money-execution flags this
# release does not implement — so existing production boots unchanged with no
# new secret. With the flag on, an incomplete or mode-contradicting
# configuration is a boot refusal rather than a first-onboarding surprise.
from .connect import ConnectConfigurationError, validate_connect_configuration  # noqa: E402

try:
    validate_connect_configuration(
        enabled=STRIPE_CONNECT_ENABLED,  # noqa: F405
        expected_mode=STRIPE_CONNECT_EXPECTED_MODE,  # noqa: F405
        platform_account_id=STRIPE_CONNECT_PLATFORM_ACCOUNT_ID,  # noqa: F405
        api_version=STRIPE_CONNECT_API_VERSION,  # noqa: F405
        webhook_secret=STRIPE_CONNECT_WEBHOOK_SECRET,  # noqa: F405
        allowed_countries=STRIPE_CONNECT_ALLOWED_COUNTRIES,  # noqa: F405
        return_url=STRIPE_CONNECT_ONBOARDING_RETURN_URL,  # noqa: F405
        refresh_url=STRIPE_CONNECT_ONBOARDING_REFRESH_URL,  # noqa: F405
        public_base_url=PAYMENTS_PUBLIC_BASE_URL,  # noqa: F405
        stripe_secret_key=STRIPE_SECRET_KEY,  # noqa: F405
        payouts_enabled=STRIPE_CONNECT_PAYOUTS_ENABLED,  # noqa: F405
        payment_environment=PAYMENTS_ENVIRONMENT,  # noqa: F405
        non_stripe_funding_enabled=(
            STRIPE_CONNECT_NON_STRIPE_FUNDING_ENABLED  # noqa: F405
        ),
    )
except ConnectConfigurationError as exc:
    raise RuntimeError(str(exc)) from None

# --- V1 handover: production safety ---
# Without its own secret the handover key derivation falls back to SECRET_KEY.
# That is a fine developer convenience and an unacceptable production posture:
# it would tie parcel-code secrecy to the same value used for session signing.
if len(HANDOVER_CODE_SECRET) < 32:  # noqa: F405
    raise RuntimeError(
        "HANDOVER_CODE_SECRET must be set to at least 32 characters in "
        "production; pickup and delivery code secrecy depends on it."
    )
if HANDOVER_CODE_SECRET == SECRET_KEY:  # noqa: F405
    raise RuntimeError(
        "HANDOVER_CODE_SECRET must differ from DJANGO_SECRET_KEY."
    )

# --- Email ---
# The Go email service carries ordinary transactional mail from `email:send`.
# Django's email backend is the trusted final boundary for secret-bearing
# messages that must never be serialized into Redis. Both send through the
# provider `EMAIL_PROVIDER` names, with the same From, Reply-To, timeout and
# credentials, which the VPS runtime injects from the mounted secret file.
_EMAIL_BACKENDS = {
    "sender_net": "apps.notifications.sender_net.SenderNetEmailBackend",
    "smtp": "django.core.mail.backends.smtp.EmailBackend",
}
if TRANSACTIONAL_EMAIL_PROVIDER not in _EMAIL_BACKENDS:  # noqa: F405
    raise RuntimeError("EMAIL_PROVIDER must be 'smtp' or 'sender_net'.")
EMAIL_BACKEND = _EMAIL_BACKENDS[TRANSACTIONAL_EMAIL_PROVIDER]  # noqa: F405
# Both backends are bounded by EMAIL_TIMEOUT (EMAIL_TIMEOUT_SECONDS, 1..10).
# Secret-bearing mail is sent from the finance worker's serial loop, so one
# stalled connection would otherwise stop payout, refund and expiry jobs.
if TRANSACTIONAL_EMAIL_ENABLED:  # noqa: F405
    from django.core.exceptions import ValidationError
    from django.core.validators import validate_email

    for _name, _address in (
        ("EMAIL_FROM_ADDR", EMAIL_FROM_ADDR),  # noqa: F405
        # Support first: a blank EMAIL_REPLY_TO means the support address.
        ("EMAIL_SUPPORT_ADDR", EMAIL_SUPPORT_ADDR),  # noqa: F405
        ("EMAIL_REPLY_TO", EMAIL_REPLY_TO),  # noqa: F405
    ):
        try:
            validate_email(_address)
        except ValidationError:
            raise RuntimeError(f"{_name} must be a single valid email address.") from None
    if not EMAIL_SENDING_DOMAIN_VERIFIED:  # noqa: F405
        raise RuntimeError(
            "EMAIL_SENDING_DOMAIN_VERIFIED must be true before enabling production email."
        )
    if not EMAIL_ACTIVATION_NOT_BEFORE:  # noqa: F405
        raise RuntimeError("Production email requires EMAIL_ACTIVATION_NOT_BEFORE.")
    if TRANSACTIONAL_EMAIL_PROVIDER == "sender_net":  # noqa: F405
        # The token travels in an Authorization header: printable ASCII with no
        # spaces. These messages never echo its value.
        if len(SENDER_NET_API_TOKEN) < 20 or not all(  # noqa: F405
            33 <= ord(character) <= 126 for character in SENDER_NET_API_TOKEN  # noqa: F405
        ):
            raise RuntimeError(
                "SENDER_NET_API_TOKEN must be set (at least 20 printable characters, "
                "no spaces) when EMAIL_PROVIDER=sender_net and EMAIL_ENABLED=true."
            )
        if EMAIL_HOST:  # noqa: F405
            raise RuntimeError(
                "EMAIL_SMTP_HOST must be empty with EMAIL_PROVIDER=sender_net: "
                "Sender.net is used through its API."
            )
    else:
        if not EMAIL_HOST:  # noqa: F405
            raise RuntimeError(
                "EMAIL_SMTP_HOST is required when EMAIL_PROVIDER=smtp and EMAIL_ENABLED=true."
            )
        if not EMAIL_USE_TLS:  # noqa: F405
            raise RuntimeError("Production SMTP email requires EMAIL_USE_TLS=true.")


from types import SimpleNamespace  # noqa: E402
from .payments import validate_payment_configuration  # noqa: E402

validate_payment_configuration(SimpleNamespace(**globals()))


class _JsonFormatter(logging.Formatter):
    """Emit a small allow-listed JSON envelope without request/PII leakage."""

    _fields = (
        "event",
        "request_id",
        "method",
        "path",
        "status",
        "duration_ms",
        "db_queries",
        "db_time_ms",
        "actor_class",
        "provider",
        "operation",
        "outcome",
        # Aggregate counts/ages from the periodic ops snapshot; numbers only.
        "ops",
    )

    def format(self, record):
        import json

        is_django_request = record.name == "django.request"
        payload = {
            "ts": self.formatTime(record, "%Y-%m-%dT%H:%M:%S%z"),
            "level": record.levelname,
            "logger": record.name,
            # Django's default request message embeds the concrete path. A
            # guest-payment capability may live in that path, so keep the
            # message generic and derive only the source-defined route below.
            "message": "django request failed" if is_django_request else record.getMessage(),
            "release": RELEASE_ID,  # noqa: F405
        }
        if is_django_request:
            request = getattr(record, "request", None)
            route = getattr(getattr(request, "resolver_match", None), "route", None)
            payload["path"] = f"/{route}" if route else "<unmatched>"
            if hasattr(record, "status_code"):
                payload["status"] = record.status_code
        for field in self._fields:
            if hasattr(record, field):
                payload[field] = getattr(record, field)
        if record.exc_info:
            payload["exception"] = self.formatException(record.exc_info)
        return json.dumps(payload, separators=(",", ":"))


LOGGING = {  # noqa: F405
    "version": 1,
    "disable_existing_loggers": False,
    "formatters": {"shiptrip_json": {"()": _JsonFormatter}},
    "handlers": {
        "console": {
            "class": "logging.StreamHandler",
            "formatter": "shiptrip_json",
        }
    },
    "loggers": {
        "shiptrip.request": {"handlers": ["console"], "level": "INFO", "propagate": False},
        "shiptrip.access": {"handlers": ["console"], "level": "INFO", "propagate": False},
        "shiptrip.ops": {"handlers": ["console"], "level": "INFO", "propagate": False},
        "shiptrip.performance": {
            "handlers": ["console"],
            "level": "INFO",
            "propagate": False,
        },
        "shiptrip.provider": {
            "handlers": ["console"],
            "level": "INFO",
            "propagate": False,
        },
        "apps": {"handlers": ["console"], "level": "INFO", "propagate": False},
        # Middleware emits safe structured 4xx records. Keep Django's own
        # request logger for 5xx tracebacks only, with the formatter above
        # replacing its concrete-path message.
        "django.request": {
            "handlers": ["console"],
            "level": "ERROR",
            "propagate": False,
        },
    },
}
