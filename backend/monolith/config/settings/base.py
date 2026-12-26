"""Base Django settings shared by dev/prod. Reads from environment via
`environ`. See backend/.env.example for the full set of variables."""

from datetime import timedelta
from pathlib import Path

import environ

BASE_DIR = Path(__file__).resolve().parent.parent.parent

env = environ.Env()
environ.Env.read_env(BASE_DIR.parent / ".env")

# --- Core ---
SECRET_KEY = env.str("DJANGO_SECRET_KEY", default="insecure-dev-key")
DEBUG = env.bool("DJANGO_DEBUG", default=False)
ALLOWED_HOSTS = env.list("DJANGO_ALLOWED_HOSTS", default=["*"])
SHIPTRIP_ENVIRONMENT = env.str("SHIPTRIP_ENVIRONMENT", default="development").lower()

# H1 dormant payout contracts. No key is needed for existing production boot.
PAYOUT_PROFILES_ENABLED = env.bool("PAYOUT_PROFILES_ENABLED", default=False)
PAYOUT_DZD_EXECUTION_ENABLED = env.bool("PAYOUT_DZD_EXECUTION_ENABLED", default=False)
STRIPE_CONNECT_ENABLED = env.bool("STRIPE_CONNECT_ENABLED", default=False)
STRIPE_CONNECT_PAYOUTS_ENABLED = env.bool(
    "STRIPE_CONNECT_PAYOUTS_ENABLED", default=False
)
STRIPE_CONNECT_NON_STRIPE_FUNDING_ENABLED = env.bool(
    "STRIPE_CONNECT_NON_STRIPE_FUNDING_ENABLED", default=False
)
FINANCE_DASHBOARD_ENABLED = env.bool("FINANCE_DASHBOARD_ENABLED", default=False)
STRIPE_CONNECT_ALLOWED_COUNTRIES = env.list(
    "STRIPE_CONNECT_ALLOWED_COUNTRIES", default=[]
)
# H2 Stripe Connect onboarding. All of these are inert while
# STRIPE_CONNECT_ENABLED is false; `config.settings.prod` refuses to boot with
# the flag on and any of them missing or contradictory.
STRIPE_CONNECT_EXPECTED_MODE = env.str(
    "STRIPE_CONNECT_EXPECTED_MODE", default="test"
).strip().lower()
STRIPE_CONNECT_PLATFORM_ACCOUNT_ID = env.str(
    "STRIPE_CONNECT_PLATFORM_ACCOUNT_ID", default=""
).strip()
STRIPE_CONNECT_API_VERSION = env.str(
    "STRIPE_CONNECT_API_VERSION", default="2026-03-25.dahlia"
).strip()
STRIPE_CONNECT_WEBHOOK_SECRET = env.str("STRIPE_CONNECT_WEBHOOK_SECRET", default="")
STRIPE_CONNECT_ONBOARDING_RETURN_URL = env.str(
    "STRIPE_CONNECT_ONBOARDING_RETURN_URL", default=""
).strip()
STRIPE_CONNECT_ONBOARDING_REFRESH_URL = env.str(
    "STRIPE_CONNECT_ONBOARDING_REFRESH_URL", default=""
).strip()
#: How long a signed onboarding return/refresh state stays valid. Stripe's own
#: Account Link expires in five minutes, but the Traveler is inside Stripe's
#: hosted flow for much longer than that before landing back here.
STRIPE_CONNECT_STATE_TTL_SECONDS = env.int(
    "STRIPE_CONNECT_STATE_TTL_SECONDS", default=3600
)
#: Stripe's published minimum for a standard EUR payout in France is 1 EUR. A
#: smaller obligation is kept owed and blocked — never rounded up, never
#: forfeited, and never marked paid. Configurable so a validated DE/ES rollout
#: is a deployment change rather than a code change.
STRIPE_CONNECT_MINIMUM_PAYOUT_EUR_CENTS = env.int(
    "STRIPE_CONNECT_MINIMUM_PAYOUT_EUR_CENTS", default=100
)
PAYOUT_DATA_KEYRING = env.str("PAYOUT_DATA_KEYRING", default="{}")
PAYOUT_DATA_ACTIVE_KEY_ID = env.str("PAYOUT_DATA_ACTIVE_KEY_ID", default="")
PAYOUT_ACCOUNT_FINGERPRINT_KEY = env.str("PAYOUT_ACCOUNT_FINGERPRINT_KEY", default="")
S3_BUCKET_PAYOUT = env.str("S3_BUCKET_PAYOUT", default="")
PAYOUT_S3_ENDPOINT_URL = env.str("PAYOUT_S3_ENDPOINT_URL", default="")
PAYOUT_S3_REGION = env.str("PAYOUT_S3_REGION", default="")
PAYOUT_S3_ACCESS_KEY = env.str("PAYOUT_S3_ACCESS_KEY", default="")
PAYOUT_S3_SECRET_KEY = env.str("PAYOUT_S3_SECRET_KEY", default="")
PAYOUT_S3_USE_PATH_STYLE = env.bool("PAYOUT_S3_USE_PATH_STYLE", default=False)

# --- Apps ---
INSTALLED_APPS = [
    "apps.admin_panel.admin_app.ShipTripAdminConfig",
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "django.contrib.messages",
    "django.contrib.staticfiles",
    "rest_framework",
    "rest_framework_simplejwt",
    "rest_framework_simplejwt.token_blacklist",
    "django_filters",
    "corsheaders",
    "apps.accounts",
    "apps.core",
    "apps.kyc",
    "apps.trips",
    "apps.locations",
    "apps.parcels",
    "apps.matching",
    "apps.deals",
    "apps.finance",
    "apps.handover",
    "apps.disputes",
    "apps.ratings",
    "apps.boosts",
    # Empty shells: their last migration drops their tables on existing databases.
    "apps.payments",
    "apps.wallet",
    "apps.verification",
    "apps.notifications",
    "apps.chat",
    "apps.discovery",
    "apps.problems",
    "apps.support",
    "apps.admin_helper",
    "apps.admin_panel",
]

MIDDLEWARE = [
    # G1: first, so it sees the final response of the guest payment page,
    # Django's 500 for an exception further in included.
    "apps.finance.guest_web.GuestPagePrivacyMiddleware",
    "django.middleware.security.SecurityMiddleware",
    "apps.core.middleware.RequestIDMiddleware",
    "whitenoise.middleware.WhiteNoiseMiddleware",
    "corsheaders.middleware.CorsMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    # R3F: the member API answers in the caller's language; every other path
    # (staff console, staff API) keeps the default language and official names.
    "apps.core.middleware.RequestLanguageMiddleware",
    "apps.core.middleware.ConsoleTimeMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
    # L14, spec 19.1: no page under /admin/ answers before the second step.
    "apps.admin_panel.two_step_middleware.AdminTwoStepMiddleware",
]

#: Spec 19.1. Every staff session passes a code from an authenticator app
#: before any console page, technical admin page or staff API answers. Only a
#: local development server may relax it; `config.settings.prod` refuses to
#: start with it false. No test turns it off: tests mark a session verified
#: with `apps.admin_panel.tests.two_step_helpers`.
ADMIN_TWO_STEP_REQUIRED = env.bool("ADMIN_TWO_STEP_REQUIRED", default=True)

ROOT_URLCONF = "config.urls"
WSGI_APPLICATION = "config.wsgi.application"
ASGI_APPLICATION = "config.asgi.application"

TEMPLATES = [
    {
        "BACKEND": "django.template.backends.django.DjangoTemplates",
        # Project templates take precedence over the ones shipped inside apps,
        # which is what lets `templates/admin/base_site.html` re-brand the
        # operations admin without vendoring any of Django's own admin
        # templates.
        "DIRS": [BASE_DIR / "templates"],
        "APP_DIRS": True,
        "OPTIONS": {
            "context_processors": [
                "django.template.context_processors.request",
                "django.contrib.auth.context_processors.auth",
                "django.contrib.messages.context_processors.messages",
            ],
        },
    },
]

# --- Database ---
DATABASES = {
    "default": {
        "ENGINE": "django.db.backends.postgresql",
        "NAME": env.str("POSTGRES_DB"),
        "USER": env.str("POSTGRES_USER"),
        "PASSWORD": env.str("POSTGRES_PASSWORD"),
        "HOST": env.str("POSTGRES_HOST", default="postgres"),
        "PORT": env.int("POSTGRES_PORT", default=5432),
        "CONN_MAX_AGE": env.int("DJANGO_DB_CONN_MAX_AGE", default=60),
        "CONN_HEALTH_CHECKS": True,
        # Our queries join many small tables and answer in milliseconds, but by
        # default Postgres spends up to 40 ms searching for the best join order
        # and 400 ms compiling (JIT) queries it overestimates.
        # The lock timeout is set for migrations only (infra/vps/runtime.py); 0 is none.
        "OPTIONS": {
            "options": "-c jit=off -c join_collapse_limit=4 "
            f"-c lock_timeout={env.int('POSTGRES_LOCK_TIMEOUT_MS', default=0)}"
        },
    }
}

# --- Auth ---
AUTH_USER_MODEL = "accounts.User"
DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

AUTH_PASSWORD_VALIDATORS = [
    {
        "NAME": "django.contrib.auth.password_validation.MinimumLengthValidator",
        "OPTIONS": {"min_length": 8},
    },
    {"NAME": "django.contrib.auth.password_validation.CommonPasswordValidator"},
    {"NAME": "django.contrib.auth.password_validation.NumericPasswordValidator"},
]

PASSWORD_HASHERS = [
    "django.contrib.auth.hashers.Argon2PasswordHasher",
    "django.contrib.auth.hashers.PBKDF2PasswordHasher",
]

# --- DRF ---
REST_FRAMEWORK = {
    "EXCEPTION_HANDLER": "apps.core.api_errors.exception_handler",
    "DEFAULT_AUTHENTICATION_CLASSES": (
        "apps.accounts.authentication.MemberJWTAuthentication",
    ),
    "DEFAULT_PERMISSION_CLASSES": ("rest_framework.permissions.IsAuthenticated",),
    "DEFAULT_THROTTLE_CLASSES": (
        "rest_framework.throttling.AnonRateThrottle",
        "rest_framework.throttling.UserRateThrottle",
    ),
    "DEFAULT_THROTTLE_RATES": {
        "anon": env.str("DRF_ANON_THROTTLE_RATE", default="60/min"),
        "user": env.str("DRF_USER_THROTTLE_RATE", default="600/min"),
        # Per member. Home alone makes two to four discovery reads.
        "matching_discovery": env.str(
            "DRF_MATCHING_DISCOVERY_THROTTLE_RATE", default="60/min"
        ),
        # Per address, for a guest browsing the public reads (discovery and
        # geography) only. Mobile carriers put hundreds of people behind one
        # IPv4 address, so this bucket is roomy (`apps.core.throttles`).
        "discovery_guest": env.str(
            "DRF_DISCOVERY_GUEST_THROTTLE_RATE", default="300/min"
        ),
        "journey_routes": env.str("DRF_JOURNEY_ROUTES_THROTTLE_RATE", default="10/min"),
        # A guest link is an unauthenticated capability, so the surface that
        # accepts it is throttled hard against token guessing.
        "guest_payment": env.str("DRF_GUEST_PAYMENT_THROTTLE_RATE", default="20/min"),
        "payment_checkout": env.str(
            "DRF_PAYMENT_CHECKOUT_THROTTLE_RATE", default="20/min"
        ),
        # Generous: a provider retry storm must not be throttled into loss.
        "payment_webhook": env.str(
            "DRF_PAYMENT_WEBHOOK_THROTTLE_RATE", default="1200/min"
        ),
        # Submitting a handover code is a guessing surface. The per-code
        # attempt budget and the sliding window in `apps.handover.services` are
        # the authoritative limits; this is the cheap outer bound that stops a
        # flood before it reaches a row lock.
        "handover_submit": env.str(
            "DRF_HANDOVER_SUBMIT_THROTTLE_RATE", default="12/min"
        ),
        # Revealing a code decrypts a stored secret and writes an audit row.
        "handover_reveal": env.str(
            "DRF_HANDOVER_REVEAL_THROTTLE_RATE", default="30/min"
        ),
        "dispute_evidence": env.str(
            "DRF_DISPUTE_EVIDENCE_THROTTLE_RATE", default="20/min"
        ),
        # Authentication and capability endpoints are deliberately scoped
        # rather than sharing the broad anonymous/user defaults.
        # Per address. Many people share one address behind a mobile
        # carrier's NAT; each sign-up still needs a new email address, which
        # gets one confirmation email, and an unconfirmed account cannot post.
        "registration": env.str("DRF_REGISTRATION_THROTTLE_RATE", default="30/hour"),
        # Protect each address and each account independently.
        "login": env.str("DRF_LOGIN_THROTTLE_RATE", default="10/min"),
        "login_account": env.str("DRF_LOGIN_ACCOUNT_THROTTLE_RATE", default="20/hour"),
        "password_reset_account": env.str(
            "DRF_PASSWORD_RESET_ACCOUNT_THROTTLE_RATE", default="5/hour"
        ),
        "password_reset": env.str(
            "DRF_PASSWORD_RESET_THROTTLE_RATE", default="5/hour"
        ),
        "email_verify": env.str(
            "DRF_EMAIL_VERIFY_THROTTLE_RATE", default="10/hour"
        ),
        # A fresh verification code is an email sent on the member's behalf.
        "email_verify_resend": env.str(
            "DRF_EMAIL_VERIFY_RESEND_THROTTLE_RATE", default="5/hour"
        ),
        # The support address is public; the bound only stops scraping loops.
        "support_contact": env.str(
            "DRF_SUPPORT_CONTACT_THROTTLE_RATE", default="30/min"
        ),
        # Per address. A provider sign-in needs a token the provider signed,
        # so there is nothing to guess; the bound only stops a flood.
        "google_signin": env.str(
            "DRF_GOOGLE_SIGNIN_THROTTLE_RATE", default="30/min"
        ),
        "apple_signin": env.str(
            "DRF_APPLE_SIGNIN_THROTTLE_RATE", default="30/min"
        ),
        # Per address (per member with a valid access token). Only a token
        # this server signed ends anything, and the phone resends a sign-out
        # until it is answered, so the bound only stops a flood; roomy for the
        # carrier NAT, and apart from the shared `anon` rate.
        "sign_out": env.str("DRF_SIGN_OUT_THROTTLE_RATE", default="300/min"),
        "media_upload": env.str("DRF_MEDIA_UPLOAD_THROTTLE_RATE", default="20/hour"),
        "media_read": env.str("DRF_MEDIA_READ_THROTTLE_RATE", default="120/min"),
        "chat_message": env.str("DRF_CHAT_MESSAGE_THROTTLE_RATE", default="60/min"),
        "support_message": env.str("DRF_SUPPORT_MESSAGE_THROTTLE_RATE", default="60/min"),
        "chat_photo": env.str("DRF_CHAT_PHOTO_THROTTLE_RATE", default="60/hour"),
        "admin_invitation": env.str(
            "DRF_ADMIN_INVITATION_THROTTLE_RATE", default="20/hour"
        ),
    },
    "DEFAULT_PAGINATION_CLASS": "rest_framework.pagination.PageNumberPagination",
    "PAGE_SIZE": 20,
}

# --- JWT (HS256, shared with Go services per CLAUDE.md G2) ---
SIMPLE_JWT = {
    "ALGORITHM": "HS256",
    "SIGNING_KEY": env.str("JWT_HS256_SECRET"),
    "ACCESS_TOKEN_LIFETIME": timedelta(
        seconds=env.int("JWT_ACCESS_TTL_SECONDS", default=300)
    ),
    "REFRESH_TOKEN_LIFETIME": timedelta(
        seconds=env.int("JWT_REFRESH_TTL_SECONDS", default=2592000)
    ),
    "LEEWAY": timedelta(seconds=env.int("JWT_LEEWAY_SECONDS", default=30)),
    "AUTH_HEADER_TYPES": ("Bearer",),
    "USER_ID_FIELD": "id",
    "USER_ID_CLAIM": "user_id",
    "TOKEN_TYPE_CLAIM": "typ",
    "JTI_CLAIM": "jti",
    "ROTATE_REFRESH_TOKENS": True,
    "BLACKLIST_AFTER_ROTATION": True,
    "USER_AUTHENTICATION_RULE": "apps.accounts.authentication.member_authentication_rule",
}

# --- Sign in with Google and Apple ---
# Each list is the `aud` a provider's token must name; an empty list switches
# that provider off (its endpoint answers 503 `<provider>_sign_in_unavailable`).
# Comma-separated; spaces around an id are dropped.
def _client_ids(name: str) -> list[str]:
    return [value.strip() for value in env.list(name, default=[]) if value.strip()]


# Google: every OAuth client id a Google ID token may name as its audience.
GOOGLE_OAUTH_CLIENT_IDS = _client_ids("GOOGLE_OAUTH_CLIENT_IDS")
# Apple: the iOS app's bundle id, which is the `aud` of its identity tokens.
APPLE_SIGN_IN_CLIENT_IDS = _client_ids("APPLE_SIGN_IN_CLIENT_IDS")
# Apple: what revoking a person's Sign in with Apple needs when they delete
# their account (`apps.accounts.apple_revoke`). The team id, the id of the
# Sign in with Apple key, and the key itself: the `.p8` file's PEM text, with
# its line breaks written as `\n` when it is kept on one line.
APPLE_TEAM_ID = env.str("APPLE_TEAM_ID", default="").strip()
APPLE_SIGN_IN_KEY_ID = env.str("APPLE_SIGN_IN_KEY_ID", default="").strip()
APPLE_SIGN_IN_PRIVATE_KEY = (
    env.str("APPLE_SIGN_IN_PRIVATE_KEY", default="").replace("\\n", "\n").strip()
)

# --- Password reset ---
PASSWORD_RESET_CODE_TTL_SECONDS = env.int(
    "PASSWORD_RESET_CODE_TTL_SECONDS",
    default=900,  # 15 minutes
)
PASSWORD_RESET_MAX_ATTEMPTS = env.int("PASSWORD_RESET_MAX_ATTEMPTS", default=5)

# --- Email verification (signup OTP) ---
EMAIL_VERIFY_CODE_TTL_SECONDS = env.int(
    "EMAIL_VERIFY_CODE_TTL_SECONDS",
    default=900,  # 15 minutes
)
EMAIL_VERIFY_MAX_ATTEMPTS = env.int("EMAIL_VERIFY_MAX_ATTEMPTS", default=5)

# --- Email ---
# Transactional obligations live in PostgreSQL. Ordinary rendered mail uses the
# `email:send` stream and the Go email worker; secret-bearing verification,
# reset, invitation and delivery-code messages use Django's trusted email
# backend so plaintext never enters Redis. Both send through the provider that
# `EMAIL_PROVIDER` names: `sender_net` (Sender.net's REST API, the production
# provider) or `smtp` (any SMTP relay; MailHog in local development).
TRANSACTIONAL_EMAIL_ENABLED = env.bool("EMAIL_ENABLED", default=False)
TRANSACTIONAL_EMAIL_PROVIDER = env.str("EMAIL_PROVIDER", default="smtp").strip().lower()
# The one Wassla address: From, Reply-To and support (the app's "Contact
# support" and every email footer). A blank value means this default.
WASSLA_CONTACT_ADDRESS = "contact@wassla.eu"
# Public links and support identity used by transactional templates. These are
# intentionally non-secret; provider credentials are injected from the
# deployment's secret file and are never exposed to request handlers.
FRONTEND_BASE_URL = env.str("FRONTEND_BASE_URL", default="")
EMAIL_SUPPORT_ADDR = (
    env.str("EMAIL_SUPPORT_ADDR", default="").strip() or WASSLA_CONTACT_ADDRESS
)
EMAIL_REPLY_TO = env.str("EMAIL_REPLY_TO", default="").strip() or EMAIL_SUPPORT_ADDR
EMAIL_FROM_NAME = env.str("EMAIL_FROM_NAME", default="Wassla").strip() or "Wassla"
EMAIL_FROM_ADDR = env.str("EMAIL_FROM_ADDR", default="").strip() or WASSLA_CONTACT_ADDRESS
from email.utils import formataddr  # noqa: E402

DEFAULT_FROM_EMAIL = formataddr((EMAIL_FROM_NAME, EMAIL_FROM_ADDR))
# Sender.net API token (`EMAIL_PROVIDER=sender_net`). A secret: only in the
# mounted secret file, never in `stack.env`, images, logs or Git.
SENDER_NET_API_TOKEN = env.str("SENDER_NET_API_TOKEN", default="").strip()
# SMTP relay (`EMAIL_PROVIDER=smtp`).
EMAIL_HOST = env.str("EMAIL_SMTP_HOST", default="")
EMAIL_PORT = env.int("EMAIL_SMTP_PORT", default=587)
EMAIL_HOST_USER = env.str("EMAIL_SMTP_USERNAME", default="")
EMAIL_HOST_PASSWORD = env.str("EMAIL_SMTP_PASSWORD", default="")
EMAIL_USE_TLS = env.bool("EMAIL_USE_TLS", default=True)
# Bounds both providers: the SMTP socket and the API's connect and read.
EMAIL_TIMEOUT = env.int("EMAIL_TIMEOUT_SECONDS", default=10)
EMAIL_RATE_LIMIT_PER_MINUTE = env.int("EMAIL_RATE_LIMIT_PER_MINUTE", default=60)
from django.utils.dateparse import parse_datetime  # noqa: E402
_email_cutoff = env.str("EMAIL_ACTIVATION_NOT_BEFORE", default="")
EMAIL_ACTIVATION_NOT_BEFORE = parse_datetime(_email_cutoff) if _email_cutoff else None
if _email_cutoff and (
    EMAIL_ACTIVATION_NOT_BEFORE is None or EMAIL_ACTIVATION_NOT_BEFORE.tzinfo is None
):
    raise RuntimeError("EMAIL_ACTIVATION_NOT_BEFORE must be an ISO timestamp with timezone.")
if not 1 <= EMAIL_TIMEOUT <= 10 or not 1 <= EMAIL_RATE_LIMIT_PER_MINUTE <= 600:
    raise RuntimeError("Email timeout must be 1..10 seconds and rate must be 1..600 per minute.")
# Separate encryption root for short-lived OTP/invitation delivery copies.
# When unset, the outbox derives a key from SECRET_KEY; production deployments
# should provide a rotated, dedicated secret instead.
TRANSACTIONAL_EMAIL_SECRET = env.str("TRANSACTIONAL_EMAIL_SECRET", default="")
EMAIL_SENDING_DOMAIN_VERIFIED = env.bool(
    "EMAIL_SENDING_DOMAIN_VERIFIED", default=False
)
# One durable reminder, scheduled from the Deal's already-snapshotted
# protection deadline. Zero disables the reminder without changing lifecycle
# policy; the V1 default is 24 hours before the 48-hour deadline.
PROTECTION_ENDING_REMINDER_SECONDS = env.int(
    "PROTECTION_ENDING_REMINDER_SECONDS", default=86_400
)

# --- Redis ---
REDIS_URL = env.str("REDIS_URL", default="redis://redis:6379/0")

# --- Firebase Cloud Messaging ----------------------------------------------
# Django resolves recipients and writes localized payloads to Redis; the Go
# notification service owns Firebase Admin HTTP. Credentials never enter a
# Django response or a mobile build. Push remains dark unless explicitly
# enabled with complete server configuration.
FCM_ENABLED = env.bool("FCM_ENABLED", default=False)
FCM_PROJECT_ID = env.str("FCM_PROJECT_ID", default="")
FCM_CREDENTIALS_PATH = env.str("FCM_CREDENTIALS_PATH", default="")
FCM_STREAM = env.str("FCM_STREAM", default="notif:fcm")
FCM_RESULTS_STREAM = env.str("FCM_RESULTS_STREAM", default="notif:fcm:results")
FCM_CONSUMER_GROUP = env.str("FCM_CONSUMER_GROUP", default="notif-fcm-workers")
# Read-only here (backlog reporting); the Go email service owns the group and
# reads the same variable names.
EMAIL_STREAM = env.str("EMAIL_STREAM", default="email:send")
EMAIL_CONSUMER_GROUP = env.str("EMAIL_CONSUMER_GROUP", default="email-send-workers")
FCM_CONSUMER_NAME = env.str("FCM_CONSUMER_NAME", default="notif-fcm-1")
FCM_RESULTS_CONSUMER_GROUP = env.str(
    "FCM_RESULTS_CONSUMER_GROUP", default="notif-fcm-results-django"
)
FCM_RESULTS_CONSUMER_NAME = env.str(
    "FCM_RESULTS_CONSUMER_NAME", default="notif-fcm-results-django-1"
)

# --- Route/location provider -------------------------------------------------
# The domain depends only on apps.routing.providers.RouteProvider. Production
# deliberately has no synthetic fallback provider: missing configuration is
# surfaced by /api/routes/provider-status and matching labels its conservative
# spatial fallback explicitly.
ROUTE_PROVIDER_CLASS = env.str("ROUTE_PROVIDER_CLASS", default="")
ROUTE_PROVIDER_OPTIONS = env.json("ROUTE_PROVIDER_OPTIONS", default={})
ROUTE_PROVIDER_CACHE_TTL_SECONDS = env.int(
    "ROUTE_PROVIDER_CACHE_TTL_SECONDS", default=86400
)
ROUTE_PROVIDER_CACHE_ALIAS = "routing"
ROUTE_PROVIDER_CACHE_URL = env.str("ROUTE_PROVIDER_CACHE_URL", default="")
ROUTE_PROVIDER_CACHE_NAMESPACE = env.str(
    "ROUTE_PROVIDER_CACHE_NAMESPACE", default="v1"
)
ROUTE_PROVIDER_MAX_EXTERNAL_CALLS_PER_MATCHING_REQUEST = env.int(
    "ROUTE_PROVIDER_MAX_EXTERNAL_CALLS_PER_MATCHING_REQUEST", default=50
)
CACHES = {
    "default": {
        "BACKEND": "django.core.cache.backends.locmem.LocMemCache",
        "LOCATION": "shiptrip-default",
    },
    "routing": (
        {
            "BACKEND": "django.core.cache.backends.redis.RedisCache",
            "LOCATION": ROUTE_PROVIDER_CACHE_URL,
            "KEY_PREFIX": "shiptrip-routing",
        }
        if ROUTE_PROVIDER_CACHE_URL
        else {
            "BACKEND": "django.core.cache.backends.locmem.LocMemCache",
            "LOCATION": "shiptrip-routing",
        }
    ),
    # Place search answers; `prod.py` keeps some in each worker's memory.
    "catalogue": {"BACKEND": "django.core.cache.backends.dummy.DummyCache"},
}

# --- Object storage ---
S3_ENDPOINT_URL = env.str("S3_ENDPOINT_URL")
S3_REGION = env.str("S3_REGION", default="us-east-1")
S3_ACCESS_KEY = env.str("S3_ACCESS_KEY")
S3_SECRET_KEY = env.str("S3_SECRET_KEY")
S3_USE_PATH_STYLE = env.bool("S3_USE_PATH_STYLE", default=bool(S3_ENDPOINT_URL))
S3_BUCKET_KYC = env.str("S3_BUCKET_KYC", default="shiptrip-kyc")
# The KYC bucket is not Django's. The Go KYC service writes it with its own
# key, and on the deployed environment that key is the *only* one granted on
# that bucket — Django's `S3_ACCESS_KEY` gets 403 AccessDenied. Presigning is a
# local HMAC and never fails, so pointing Django's credential at this bucket
# does not raise: it returns a URL the browser is then denied, which is exactly
# how the admin console came to render a broken KYC image.
#
# These variables already exist in the deployment contract — `infra/vps/launcher.py`
# maps `KYC_S3_*` onto the KYC child process's own `S3_*` — so Django reads the
# same pair rather than a new secret being minted. They fall back to the generic
# credential, which is the correct behaviour for local/compose environments
# where one key owns every bucket.
KYC_S3_ENDPOINT_URL = env.str("KYC_S3_ENDPOINT_URL", default=S3_ENDPOINT_URL)
KYC_S3_REGION = env.str("KYC_S3_REGION", default=S3_REGION)
KYC_S3_ACCESS_KEY = env.str("KYC_S3_ACCESS_KEY", default="")
KYC_S3_SECRET_KEY = env.str("KYC_S3_SECRET_KEY", default="")
KYC_S3_USE_PATH_STYLE = env.bool("KYC_S3_USE_PATH_STYLE", default=S3_USE_PATH_STYLE)
S3_BUCKET_PARCEL = env.str("S3_BUCKET_PARCEL", default="shiptrip-parcel")
# Flight proof is journey evidence, not identity evidence, and Django writes
# it with Django's own credential. Hosting it in the KYC bucket coupled it to
# a credential that belongs to the Go KYC service instead — which is exactly
# how every deployed proof upload came to fail with AccessDenied. It shares
# the private media bucket with dispute evidence, which has the same shape:
# private objects Django writes and serves back only through a presigned,
# authorised admin redirect.
S3_BUCKET_PROOF = env.str("S3_BUCKET_PROOF", default=S3_BUCKET_PARCEL)
#: Lifetime of a signed parcel item-photo URL, in seconds. Minutes, not hours:
#: a link forwarded out of the app should stop working quickly, and the client
#: asks for a fresh one whenever it needs to render the image again.
PARCEL_MEDIA_URL_TTL_SECONDS = env.int("PARCEL_MEDIA_URL_TTL_SECONDS", default=300)
#: How long an uploaded-but-unposted item photo or product proof is kept before
#: the hourly media purge (`apps.core.retention`) deletes it. Long enough that a
#: sender can leave the form, come back and still post.
PARCEL_STAGED_MEDIA_TTL_HOURS = env.int("PARCEL_STAGED_MEDIA_TTL_HOURS", default=48)
#: Lifetime of a signed profile-photo URL, in seconds (spec 21). Every payload
#: that shows a person signs a fresh one when it is read, nothing caches it,
#: and the app caches the image by its `version`, so the URL only has to
#: outlive one page being scrolled. A removed photo's object is deleted, so
#: its old URLs stop working at once whatever this says.
PROFILE_PHOTO_URL_TTL_SECONDS = env.int("PROFILE_PHOTO_URL_TTL_SECONDS", default=1800)

# --- gRPC ---
GRPC_AUTH_MODE = env.str("GRPC_AUTH_MODE", default="bearer")
GRPC_BEARER_TOKEN = env.str("GRPC_BEARER_TOKEN", default="")
GRPC_DJANGO_BIND = env.str("GRPC_DJANGO_BIND", default="0.0.0.0:50051")
GRPC_TLS_CA_CERT = env.str("GRPC_TLS_CA_CERT", default="")
GRPC_TLS_SERVER_CERT = env.str("GRPC_TLS_SERVER_CERT", default="")
GRPC_TLS_SERVER_KEY = env.str("GRPC_TLS_SERVER_KEY", default="")

# --- V1 payments -------------------------------------------------------------
# Credentials only. Everything commercial (which providers are on, the deposit
# formula, the EUR->DZD rate) lives in the versioned BusinessSettingsVersion
# policy, not here, so it is audited and snapshotted rather than redeployed.
#
# `PAYMENTS_ALLOW_MOCK_PROVIDER` is the single switch that makes the test rail
# reachable at all. It defaults off, `config.settings.prod` refuses to start
# when it is on, and nothing anywhere falls back to mock when a real provider
# is misconfigured — a missing credential fails the checkout instead.
PAYMENTS_ALLOW_MOCK_PROVIDER = env.bool("PAYMENTS_ALLOW_MOCK_PROVIDER", default=False)
PAYMENTS_ENVIRONMENT = env.str("PAYMENTS_ENVIRONMENT", default="test")
PAYMENTS_PUBLIC_BASE_URL = env.str("PAYMENTS_PUBLIC_BASE_URL", default="")

# --- V1 handover codes ---
# Root secret for pickup/delivery code hashing and sealing. Deliberately its own
# variable: rotating or losing the Django SECRET_KEY is a session/signing event,
# not a parcel-handover event, and the two should not share a blast radius.
# Production refuses to boot without it; development and tests derive a
# deterministic fallback from SECRET_KEY (see apps.handover.codes).
HANDOVER_CODE_SECRET = env.str("HANDOVER_CODE_SECRET", default="")
# Dispute evidence is Django's own write, like parcel media and flight proof,
# so it defaults to the private media bucket Django's credential owns. It must
# never fall back to the KYC bucket: that is the Go service's, and a fallback
# onto it would reproduce the 8F-A AccessDenied failure on a dispute instead.
S3_BUCKET_DISPUTE = env.str("S3_BUCKET_DISPUTE", default=S3_BUCKET_PARCEL)
#: Lifetime of a signed dispute-evidence download URL, in seconds.
DISPUTE_EVIDENCE_URL_TTL_SECONDS = env.int(
    "DISPUTE_EVIDENCE_URL_TTL_SECONDS", default=300
)
PAYMENTS_PROVIDER_TIMEOUT_SECONDS = env.int(
    "PAYMENTS_PROVIDER_TIMEOUT_SECONDS", default=15
)
PAYMENTS_PROVIDER_CONNECT_TIMEOUT_SECONDS = env.float(
    "PAYMENTS_PROVIDER_CONNECT_TIMEOUT_SECONDS", default=3.05
)
PAYMENTS_PROVIDER_READ_TIMEOUT_SECONDS = env.float(
    "PAYMENTS_PROVIDER_READ_TIMEOUT_SECONDS",
    default=float(PAYMENTS_PROVIDER_TIMEOUT_SECONDS),
)

STRIPE_SECRET_KEY = env.str("STRIPE_SECRET_KEY", default="")
STRIPE_WEBHOOK_SECRET = env.str("STRIPE_WEBHOOK_SECRET", default="")
STRIPE_PUBLISHABLE_KEY = env.str("STRIPE_PUBLISHABLE_KEY", default="")
STRIPE_API_BASE = env.str("STRIPE_API_BASE", default="https://api.stripe.com")
# Pinned: from 2025-03-31 on, a payment made in the payer's own currency still
# reads as euros in `currency` and `amount_total`.
STRIPE_API_VERSION = env.str("STRIPE_API_VERSION", default="2026-03-25.dahlia")
STRIPE_WEBHOOK_TOLERANCE_SECONDS = env.int(
    "STRIPE_WEBHOOK_TOLERANCE_SECONDS", default=300
)

# Chargily signs webhooks with the API secret key; the separate override exists
# so the two can be rotated independently if Chargily ever splits them.
CHARGILY_SECRET_KEY = env.str("CHARGILY_SECRET_KEY", default="")
CHARGILY_WEBHOOK_SECRET = env.str("CHARGILY_WEBHOOK_SECRET", default="")
CHARGILY_API_BASE = env.str(
    "CHARGILY_API_BASE", default="https://pay.chargily.net/api/v2"
)

# --- I18n ---
LANGUAGE_CODE = "en"
LANGUAGES = (
    ("en", "English"),
    ("fr", "French"),
    ("ar", "Arabic"),
)
LOCALE_PATHS = (BASE_DIR / "locale",)
TIME_ZONE = "UTC"
USE_I18N = True
USE_TZ = True

# --- Static ---
STATIC_URL = "static/"
STATIC_ROOT = BASE_DIR / "staticfiles"
STORAGES = {
    "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
    "staticfiles": {
        "BACKEND": "whitenoise.storage.CompressedManifestStaticFilesStorage"
    },
}

# --- CORS (dev only) ---
CORS_ALLOW_ALL_ORIGINS = DEBUG
CORS_ALLOWED_ORIGINS = env.list("CORS_ALLOWED_ORIGINS", default=[])
CSRF_TRUSTED_ORIGINS = env.list("CSRF_TRUSTED_ORIGINS", default=[])

# Injected by the release pipeline (git SHA, image digest, or release tag).
# It is metadata only and is safe to expose on internal health responses.
RELEASE_ID = env.str("RELEASE_ID", default="unknown")

# Vendor-neutral performance evidence. Production records slow summaries;
# TEST/staging may opt into query timing without retaining SQL text.
PERFORMANCE_SLOW_REQUEST_MS = env.float(
    "PERFORMANCE_SLOW_REQUEST_MS", default=500.0
)
PERFORMANCE_DB_METRICS_ENABLED = env.bool(
    "PERFORMANCE_DB_METRICS_ENABLED", default=False
)
# One allow-listed `http_request` line per request (route template, status,
# duration, actor class). It is the only access log: Gunicorn's own would
# write concrete paths, and with them guest payment capabilities.
PERFORMANCE_ACCESS_LOG_ENABLED = env.bool(
    "PERFORMANCE_ACCESS_LOG_ENABLED", default=True
)

# Bound parsing before endpoint-level MIME/semantic validation. The private
# media APIs enforce a 10 MiB object limit; two extra MiB cover multipart
# framing without allowing arbitrary request bodies to spool indefinitely.
DATA_UPLOAD_MAX_MEMORY_SIZE = env.int(
    "DATA_UPLOAD_MAX_MEMORY_SIZE", default=12 * 1024 * 1024
)
FILE_UPLOAD_MAX_MEMORY_SIZE = env.int(
    "FILE_UPLOAD_MAX_MEMORY_SIZE", default=10 * 1024 * 1024
)
