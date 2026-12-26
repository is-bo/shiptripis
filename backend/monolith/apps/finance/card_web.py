"""Wassla's own card page: mounts Stripe's Checkout Elements SDK for one attempt."""

from __future__ import annotations

import logging
import secrets

from django.conf import settings
from django.http import HttpRequest, HttpResponse, HttpResponseRedirect
from django.shortcuts import render
from django.urls import reverse
from django.utils.cache import patch_cache_control
from django.views.decorators.debug import sensitive_variables
from django.views.decorators.http import require_GET

from .card_copy import CARD_COPY
from .guest_web import (
    COPY as GUEST_COPY,
    LANGUAGE_NAMES,
    LANGUAGES,
    _amount,
    _language,
    _throttled,
    language_for_attempt,
)
from .mode_safety import require_object_mode
from .models import HELD_PAYMENT, PaymentAttempt, PaymentProvider
from .payment_return_web import RETURN_COPY
from .providers import ProviderError, ProviderNotConfigured, get_gateway
from .services import resolve_card_page_attempt

logger = logging.getLogger(__name__)

_SCRIPT_TEXT_KEYS = (
    "pay",
    "paying",
    "keep_open",
    "safe",
    "refused_title",
    "refused_body",
    "failed_title",
    "failed_body",
    "try_again",
)


def _apply_headers(response: HttpResponse, nonce: str) -> HttpResponse:
    response["Content-Security-Policy"] = (
        "default-src 'none'; "
        f"script-src 'nonce-{nonce}' https://js.stripe.com https://*.js.stripe.com; "
        "frame-src https://js.stripe.com https://*.js.stripe.com https://hooks.stripe.com; "
        "connect-src https://api.stripe.com; "
        "img-src 'self' data: https://*.stripe.com; "
        "font-src 'self'; "
        "style-src 'self' 'unsafe-inline'; "
        "base-uri 'none'; "
        "form-action 'self'; "
        "frame-ancestors 'none'"
    )
    response["Cross-Origin-Opener-Policy"] = "same-origin-allow-popups"
    response["Referrer-Policy"] = "strict-origin"
    patch_cache_control(response, private=True, no_store=True)
    return response


def _done_url(attempt: PaymentAttempt, lang: str) -> str:
    base = str((attempt.checkout_request or {}).get("success_url") or "")
    if not base:
        base = f"{reverse('payment-return', args=[attempt.order.public_reference])}?result=success"
    sep = "&" if "?" in base else "?"
    return f"{base}{sep}lang={lang}"


def _fonts(request: HttpRequest, lang: str) -> list[dict[str, str]]:
    origin = (
        getattr(settings, "PAYMENTS_PUBLIC_BASE_URL", "").rstrip("/")
        or request.build_absolute_uri("/").rstrip("/")
    )
    family, path = (
        ("Noto Sans Arabic", "/assets/fonts/notosansarabic.woff2")
        if lang == "ar"
        else ("DM Sans", "/assets/fonts/dmsans.woff2")
    )
    return [
        {"family": family, "src": f"url({origin}{path})", "weight": w, "display": "swap"}
        for w in ("400", "600")
    ]


def _render(
    request: HttpRequest,
    lang: str,
    state: str,
    *,
    status: int,
    nonce: str,
    extra: dict | None = None,
) -> HttpResponse:
    context = {
        "state": state,
        "lang": lang,
        "dir": "rtl" if lang == "ar" else "ltr",
        "languages": [
            {
                "code": code,
                "name": LANGUAGE_NAMES[code],
                "current": code == lang,
                "href": f"?lang={code}",
            }
            for code in LANGUAGES
        ],
        "t": CARD_COPY[lang],
        "amount_display": "",
        "purpose": "",
        "is_guest": False,
        "receipt_email": "",
        "held_title": "",
        "held_body": "",
        "check_href": f"?lang={lang}" if state == "unavailable" else "",
        "page_data": {},
        "csp_nonce": nonce,
        "referrer_policy": "strict-origin",
        **(extra or {}),
    }
    return _apply_headers(render(request, "payments/card.html", context, status=status), nonce)


@require_GET
@sensitive_variables("token", "session", "page_data")
def card_payment_page(request: HttpRequest, token: str) -> HttpResponse:
    nonce = secrets.token_urlsafe(18)
    if _throttled(request):
        return _render(request, _language(request), "unavailable", status=429, nonce=nonce)

    attempt = resolve_card_page_attempt(token)
    if attempt is None:
        return _render(request, _language(request), "inactive", status=404, nonce=nonce)

    lang = language_for_attempt(request, attempt)
    done = _done_url(attempt, lang)
    if (
        attempt.status in (PaymentAttempt.Status.SUCCEEDED, PaymentAttempt.Status.PROCESSING)
        or PaymentAttempt.objects.filter(HELD_PAYMENT, pk=attempt.pk).exists()
    ):
        return _apply_headers(HttpResponseRedirect(done), nonce)
    if (
        attempt.provider != PaymentProvider.STRIPE
        or attempt.status != PaymentAttempt.Status.CHECKOUT_PENDING
    ):
        return _render(request, lang, "inactive", status=404, nonce=nonce)

    try:
        require_object_mode(attempt.provider_mode)
        gateway = get_gateway(attempt.provider)
        publishable_key = getattr(gateway, "publishable_key", "")
        if not publishable_key:
            raise ProviderNotConfigured("STRIPE_PUBLISHABLE_KEY is not configured.")
        session = gateway.card_page_session(attempt.provider_session_id)
    except ProviderError as exc:
        logger.warning(
            "finance.card_page_session_unavailable attempt=%s code=%s",
            attempt.pk,
            exc.code,
        )
        return _render(request, lang, "unavailable", status=503, nonce=nonce)

    if session.status == "complete":
        return _apply_headers(HttpResponseRedirect(done), nonce)
    # Being closed means replaced by another checkout: this one takes no money.
    if session.status == "expired" or attempt.close_requested_at is not None:
        return _render(request, lang, "inactive", status=404, nonce=nonce)
    if session.status != "open" or not session.client_secret:
        logger.warning(
            "finance.card_page_unexpected_status attempt=%s status=%s",
            attempt.pk,
            session.status,
        )
        return _render(request, lang, "unavailable", status=503, nonce=nonce)

    is_guest = attempt.guest_link_id is not None
    amount_display = _amount(attempt.amount_eur_cents, lang)
    t = CARD_COPY[lang]
    ret = RETURN_COPY[lang]
    page_data = {
        "key": publishable_key,
        "client_secret": session.client_secret,
        "locale": lang,
        "local": bool((attempt.checkout_request or {}).get("local_currency", False)),
        "done": done,
        "euros": amount_display,
        "notes": {
            "Africa/Algiers": GUEST_COPY[lang]["euros_DZ"],
            "Africa/Tunis": GUEST_COPY[lang]["euros_TN"],
        },
        "fonts": _fonts(request, lang),
        "texts": {key: t[key] for key in _SCRIPT_TEXT_KEYS},
    }
    return _render(
        request,
        lang,
        "pay",
        status=200,
        nonce=nonce,
        extra={
            "amount_display": amount_display,
            "purpose": GUEST_COPY[lang].get(
                f"purpose_{attempt.order.purpose}", GUEST_COPY[lang]["purpose_other"]
            ),
            "is_guest": is_guest,
            "receipt_email": attempt.guest_email if is_guest else "",
            "held_title": ret["held_guest"] if is_guest else ret["held_app"],
            "held_body": ret["held_body"],
            "page_data": page_data,
        },
    )
