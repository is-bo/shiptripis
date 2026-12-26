"""Copy, state decision, context and views for the payout setup page.

This module owns the words, screen choice, safe opening and form-secret handoff
for Stripe's embedded payout setup page. The screen is decided strictly from
the server's own `StripePayoutAccount` row through `evaluate_readiness`, never
from a query parameter or from the fact that the person left the form.

No account data enters the rendered context: not a name, email, id, country,
amount or bank.
"""

from __future__ import annotations

import hashlib
import logging
import secrets

from django.conf import settings
from django.core.cache import cache
from django.core.exceptions import PermissionDenied, ValidationError
from django.http import (
    HttpRequest,
    HttpResponse,
    HttpResponseRedirect,
    JsonResponse,
)
from django.shortcuts import render
from django.urls import reverse
from django.views.decorators.http import require_http_methods
from rest_framework.throttling import AnonRateThrottle

from .guest_web import LANGUAGE_NAMES, LANGUAGES, _language, stripe_fonts
from .payment_return_web import APP_LINK
from .payout_accounts import (
    STATE_OPEN,
    STATE_PAGE,
    STATUS_NEEDS_ATTENTION,
    STATUS_SETUP_REQUIRED,
    STATUS_UNAVAILABLE,
    ConnectUnavailable,
    account_country,
    evaluate_readiness,
    payout_currency,
    read_onboarding_state,
    refresh_account,
    resolve_state_account,
    setup_form_secret,
    sign_onboarding_state,
    state_ttl,
)
from .providers.base import ProviderError

logger = logging.getLogger(__name__)

SETUP_COOKIE_NAME = "wassla_payout_setup"
_REFRESH_COOLDOWN_SECONDS = 15

SETUP_STATES = (
    "start",
    "missing",
    "unfinished",
    "checking",
    "ready",
    "problem",
    "error",
    "expired",
)

#: French and Arabic lines follow the approved drawings verbatim where a line
#: exists. Support labels in `problem_body` match `profileTitle` and
#: `actionContactSupport` in `mobile/lib/l10n/app_{en,fr,ar}.arb`.
SETUP_COPY: dict[str, dict[str, str]] = {
    "en": {
        "title": "Wassla — payout setup",
        "languages": "Language",
        "start_title": "Receive your earnings in euros",
        "start_title_local": "Receive your earnings",
        "start_body": "You only do this once. Have ready:",
        "start_body_local": (
            "Your earnings are counted in euros and reach your bank in "
            "{currency}. You only do this once. Have ready:"
        ),
        "need_id_title": "Your ID document",
        "need_id_body": "In case you're asked for it",
        "need_iban_title": "Your IBAN",
        "need_iban_body": "An account in your name",
        "need_bank_title": "Your bank details",
        "need_bank_body_local": "An account in your name, in {currency}",
        "need_phone_title": "Your phone",
        "need_phone_body": "To receive a code",
        "iban_hint": "Your IBAN goes straight to Stripe. Wassla never sees it.",
        "bank_hint": (
            "Your bank details go straight to Stripe. Wassla never sees them."
        ),
        "form_lang_label": "Form language",
        "glossary_title": "Form word meanings",
        "glossary_fr_heading": "French",
        "glossary_en_heading": "English",
        "missing_title": "Something is missing",
        "missing_body": "Stripe asks for it here. The rest is saved.",
        "unfinished_title": "Not finished yet",
        "unfinished_body": (
            "What you completed is saved. Pick up where you left off."
        ),
        "unfinished_row_title": "Your earnings will wait",
        "unfinished_row_body": "They go out once setup is complete",
        "continue_setup": "Continue",
        "later": "Later",
        "checking_title": "Stripe is checking your details",
        "checking_body": "You don't have to do anything.",
        "checking_row_title": "We'll let you know",
        "checking_row_body": (
            "As soon as setup is complete, or if anything is missing"
        ),
        "ready_title": "Your account is ready",
        "ready_body": "You can receive your earnings.",
        "ready_row_title": "48 hours after delivery",
        "ready_row_body": "Your earnings go to your bank",
        "problem_title": "There is a problem with your payout account",
        "problem_body": (
            "Write to us from Profile, Contact support in the Wassla app."
        ),
        "error_title": "The form didn't open",
        "error_body": "Nothing is lost. Check your connection and try again.",
        "retry": "Try again",
        "expired_title": "This link has expired",
        "expired_body": (
            "Go back to Wassla and tap the button again to get a new one."
        ),
        "back_to_app": "Back to Wassla",
        "back_caption": "Or close this page.",
        "loading": "Loading the form",
        "noscript": "Turn on JavaScript in your browser to set up payouts.",
    },
    "fr": {
        "title": "Wassla — vos versements",
        "languages": "Langue",
        "start_title": "Recevez vos gains en euros",
        "start_title_local": "Recevez vos gains",
        "start_body": "À faire une seule fois. Ayez sous la main :",
        "start_body_local": (
            "Vos gains sont comptés en euros et arrivent sur votre compte en "
            "{currency}. À faire une seule fois. Ayez sous la main :"
        ),
        "need_id_title": "Votre pièce d’identité",
        "need_id_body": "Au cas où on vous la demande",
        "need_iban_title": "Votre IBAN",
        "need_iban_body": "Un compte à votre nom",
        "need_bank_title": "Vos coordonnées bancaires",
        "need_bank_body_local": "Un compte à votre nom, en {currency}",
        "need_phone_title": "Votre téléphone",
        "need_phone_body": "Pour recevoir un code",
        "iban_hint": (
            "Votre IBAN va directement à Stripe. Wassla ne le voit pas."
        ),
        "bank_hint": (
            "Vos coordonnées bancaires vont directement à Stripe. Wassla ne "
            "les voit pas."
        ),
        "form_lang_label": "Langue du formulaire",
        "glossary_title": "Sens des mots du formulaire",
        "glossary_fr_heading": "En français",
        "glossary_en_heading": "En anglais",
        "missing_title": "Il manque une information",
        "missing_body": "Stripe vous la demande ici. Le reste est gardé.",
        "unfinished_title": "Pas encore terminé",
        "unfinished_body": (
            "Les étapes validées sont gardées. Vous reprenez où vous en étiez."
        ),
        "unfinished_row_title": "Vos gains vous attendront",
        "unfinished_row_body": "Ils partent une fois le compte prêt",
        "continue_setup": "Reprendre",
        "later": "Plus tard",
        "checking_title": "Stripe vérifie vos informations",
        "checking_body": "Vous n’avez rien à faire.",
        "checking_row_title": "On vous prévient",
        "checking_row_body": (
            "Dès que votre compte est prêt, ou s’il manque quelque chose"
        ),
        "ready_title": "Votre compte est prêt",
        "ready_body": "Vous pouvez recevoir vos gains.",
        "ready_row_title": "48 h après la livraison",
        "ready_row_body": "Vos gains partent vers votre banque",
        "problem_title": "Il y a un problème avec votre compte",
        "problem_body": (
            "Écrivez-nous depuis Profil, Contacter le support dans "
            "l’application Wassla."
        ),
        "error_title": "Le formulaire ne s’ouvre pas",
        "error_body": (
            "Rien n’est perdu. Vérifiez votre connexion et réessayez."
        ),
        "retry": "Réessayer",
        "expired_title": "Ce lien a expiré",
        "expired_body": (
            "Revenez dans Wassla et appuyez à nouveau sur le bouton pour en "
            "obtenir un nouveau."
        ),
        "back_to_app": "Retour à Wassla",
        "back_caption": "Ou fermez cette page.",
        "loading": "Chargement du formulaire",
        "noscript": "Activez JavaScript dans votre navigateur pour configurer vos versements.",
    },
    "ar": {
        "title": "Wassla — استلام أرباحك",
        "languages": "اللغة",
        "start_title": "استلم أرباحك باليورو",
        "start_title_local": "استلم أرباحك",
        "start_body": "خطوة تقوم بها مرة واحدة. جهّز ما يلي:",
        "start_body_local": (
            "تُحسب أرباحك باليورو وتصل إلى حسابك {currency}. خطوة تقوم بها "
            "مرة واحدة. جهّز ما يلي:"
        ),
        "need_id_title": "بطاقة هويتك أو جواز سفرك",
        "need_id_body": "قد تُطلب منك",
        "need_iban_title": "رقم حسابك (IBAN)",
        "need_iban_body": "حساب باسمك",
        "need_bank_title": "بيانات حسابك المصرفي",
        "need_bank_body_local": "حساب باسمك {currency}",
        "need_phone_title": "هاتفك",
        "need_phone_body": "لاستلام رمز التأكيد",
        "iban_hint": "يصل رقم حسابك إلى Stripe مباشرة. لا تراه Wassla.",
        "bank_hint": (
            "تصل بيانات حسابك المصرفي إلى Stripe مباشرة. لا تراها Wassla."
        ),
        "form_lang_label": "لغة النموذج",
        "glossary_title": "معاني كلمات النموذج",
        "glossary_fr_heading": "الفرنسية",
        "glossary_en_heading": "الإنجليزية",
        "missing_title": "هناك معلومة ناقصة",
        "missing_body": "تطلبها منك Stripe هنا. الباقي محفوظ.",
        "unfinished_title": "لم يكتمل الإعداد بعد",
        "unfinished_body": "الخطوات التي أكملتها محفوظة. تابع من حيث توقفت.",
        "unfinished_row_title": "أرباحك ستنتظرك",
        "unfinished_row_body": "تُرسل عندما يصبح الحساب جاهزًا",
        "continue_setup": "متابعة الإعداد",
        "later": "لاحقًا",
        "checking_title": "تتحقق Stripe من معلوماتك",
        "checking_body": "ليس عليك فعل أي شيء.",
        "checking_row_title": "سنخبرك",
        "checking_row_body": "عندما يصبح حسابك جاهزًا أو إذا نقص شيء",
        "ready_title": "حسابك جاهز",
        "ready_body": "يمكنك الآن استلام أرباحك.",
        "ready_row_title": "بعد 48 ساعة من التسليم",
        "ready_row_body": "تُرسل أرباحك إلى مصرفك",
        "problem_title": "هناك مشكلة في حساب استلام أرباحك",
        "problem_body": (
            "راسلنا من الحساب ثم التواصل مع الدعم في تطبيق Wassla."
        ),
        "error_title": "لا يمكن فتح النموذج",
        "error_body": "لم يضِع شيء. تحقّق من اتصالك وأعد المحاولة.",
        "retry": "أعد المحاولة",
        "expired_title": "انتهت صلاحية هذا الرابط",
        "expired_body": (
            "عد إلى Wassla واضغط على الزر مجددًا للحصول على رابط جديد."
        ),
        "back_to_app": "العودة إلى Wassla",
        "back_caption": "أو أغلق هذه الصفحة.",
        "loading": "جارٍ تحميل النموذج",
        "noscript": "فعّل JavaScript في متصفحك لإعداد استلام أرباحك.",
    },
}

#: Word lists shown only in Arabic on `start` and `missing`.
FORM_GLOSSARY_FR: tuple[tuple[str, str], ...] = (
    ("Prénom", "الاسم الشخصي"),
    ("Nom", "اسم العائلة"),
    ("Date de naissance", "تاريخ الميلاد"),
    ("Adresse", "العنوان"),
    ("Compte bancaire", "الحساب المصرفي"),
    ("Pièce d’identité", "وثيقة الهوية"),
    ("Continuer", "متابعة"),
)

FORM_GLOSSARY_EN: tuple[tuple[str, str], ...] = (
    ("First name", "الاسم الشخصي"),
    ("Last name", "اسم العائلة"),
    ("Date of birth", "تاريخ الميلاد"),
    ("Address", "العنوان"),
    ("Bank account", "الحساب المصرفي"),
    ("ID document", "وثيقة الهوية"),
    ("Continue", "متابعة"),
)

_CURRENCY_NAMES: dict[str, dict[str, str]] = {
    "en": {
        "gbp": "British pounds",
        "usd": "US dollars",
        "cad": "Canadian dollars",
        "chf": "Swiss francs",
    },
    "fr": {
        "gbp": "livres sterling",
        "usd": "dollars américains",
        "cad": "dollars canadiens",
        "chf": "francs suisses",
    },
    "ar": {
        "gbp": "بالجنيه الإسترليني",
        "usd": "بالدولار الأمريكي",
        "cad": "بالدولار الكندي",
        "chf": "بالفرنك السويسري",
    },
}
# CH uses an IBAN; GB, US and CA do not.
_NO_IBAN_CURRENCIES = frozenset({"gbp", "usd", "cad"})

_HEADING = {state: f"{state}_title" for state in SETUP_STATES}
_BODY = {state: f"{state}_body" for state in SETUP_STATES}


def setup_state(account, *, left_form: bool) -> str:
    """Choose the page state from the server's account row alone.

    Order matters: `ready` and problem states outrank incomplete details, and
    unsubmitted details (even with a pending capability) outrank `missing` so
    the person is offered the form rather than told Stripe is checking.
    """

    verdict = evaluate_readiness(account)
    if verdict.ready:
        return "ready"
    if verdict.status in (STATUS_NEEDS_ATTENTION, STATUS_UNAVAILABLE):
        return "problem"
    if not account.details_submitted:
        return "unfinished" if left_form else "start"
    if verdict.status == STATUS_SETUP_REQUIRED:
        return "missing"
    return "checking"


def _form_locale(lang: str) -> str:
    return "en" if lang == "en" else "fr"


def setup_context(
    lang: str,
    state: str,
    *,
    nonce: str = "",
    page_data: dict | None = None,
    retry_href: str = "",
    bank_currency: str = "",
) -> dict:
    """Build the template context with no account data whatsoever."""

    t = SETUP_COPY[lang]
    cur = (bank_currency or "").lower()
    currency_name = _CURRENCY_NAMES[lang].get(cur) if state == "start" else None
    if currency_name:
        t = {
            **t,
            "start_title": t["start_title_local"],
            "start_body": t["start_body_local"].format(currency=currency_name),
            "need_iban_body": t["need_bank_body_local"].format(currency=currency_name),
        }
        if cur in _NO_IBAN_CURRENCIES:
            t["need_iban_title"] = t["need_bank_title"]
            t["iban_hint"] = t["bank_hint"]
    context = {
        "lang": lang,
        "dir": "rtl" if lang == "ar" else "ltr",
        "t": t,
        "state": state,
        "heading": t[_HEADING[state]],
        "body": t[_BODY[state]],
        "languages": [
            {
                "code": code,
                "name": LANGUAGE_NAMES[code],
                "current": code == lang,
                "href": f"?lang={code}",
            }
            for code in LANGUAGES
        ],
        "app_link": APP_LINK,
        "csp_nonce": nonce,
        "referrer_policy": "strict-origin",
        "page_data": page_data,
        "retry_href": retry_href,
    }
    if lang == "ar" and state in ("start", "missing"):
        context["glossary_fr"] = FORM_GLOSSARY_FR
        context["glossary_en"] = FORM_GLOSSARY_EN
    return context


class _AddressThrottle(AnonRateThrottle):
    """One bucket per client address, signed in or not (as GuestPaymentThrottle)."""

    def get_cache_key(self, request, view):
        return self.cache_format % {
            "scope": self.scope,
            "ident": self.get_ident(request),
        }


class PayoutSetupPageThrottle(_AddressThrottle):
    scope = "payout_setup_page"


class PayoutSetupSecretThrottle(_AddressThrottle):
    scope = "payout_setup_secret"


def _apply_setup_headers(response: HttpResponse) -> HttpResponse:
    response["Cache-Control"] = "no-store, private"
    response["Referrer-Policy"] = "strict-origin"
    # Stripe's sign-in window needs its opener; production's same-origin default would cut it.
    response["Cross-Origin-Opener-Policy"] = "unsafe-none"
    response["X-Robots-Tag"] = "noindex"
    return response


def _csp(nonce: str) -> str:
    return (
        "default-src 'none'; "
        f"script-src 'nonce-{nonce}' https://connect-js.stripe.com https://js.stripe.com; "
        "frame-src https://connect-js.stripe.com https://js.stripe.com; "
        "connect-src 'self'; "
        "img-src 'self' data: https://*.stripe.com; "
        "font-src 'self'; "
        "style-src 'self' 'unsafe-inline'; "
        "base-uri 'none'; "
        "form-action 'none'; "
        "frame-ancestors 'none'"
    )


def _check_throttle(request: HttpRequest, throttle_cls) -> str | None:
    try:
        allowed = throttle_cls().allow_request(request, None)
    except Exception:  # noqa: BLE001 - fail closed when the cache cannot answer
        logger.warning("finance.payout_setup_throttle_cache_unavailable")
        return "unavailable"
    return None if allowed else "throttled"


def _render_page(
    request: HttpRequest,
    lang: str,
    state: str,
    *,
    status: int = 200,
    bank_currency: str = "",
) -> HttpResponse:
    page_data = None
    if state in ("start", "missing"):
        key = str(getattr(settings, "STRIPE_PUBLISHABLE_KEY", "") or "").strip()
        if not key:
            state, status = "error", 503
        else:
            form_locale = _form_locale(lang)
            page_data = {
                "key": key,
                "locale": form_locale,
                "url": reverse("payout-stripe-setup"),
                "lang": lang,
                "fonts": stripe_fonts(request, form_locale),
            }
    nonce = secrets.token_urlsafe(18)
    response = render(
        request,
        "payments/payout_setup.html",
        setup_context(
            lang,
            state,
            nonce=nonce,
            page_data=page_data,
            # An empty address is this one: an unused link is tried again as it is.
            retry_href="" if "state" in request.GET else f"?lang={lang}",
            bank_currency=bank_currency,
        ),
        status=status,
    )
    response["Content-Security-Policy"] = _csp(nonce)
    return response


def _read_page_cookie(request: HttpRequest) -> dict:
    raw = request.COOKIES.get(SETUP_COOKIE_NAME, "")
    if not raw:
        raise ValidationError("Missing payout setup cookie.")
    return read_onboarding_state(raw, purpose=STATE_PAGE)


def _refresh_account_cooled(account, *, left_form: bool):
    """Re-read readiness from Stripe with a short per-account cooldown.

    Leaving the form has its own cooldown: a traveler who finishes seconds after
    the page opened must not be shown what Stripe said before.

    The cooldown is a convenience, not a control, so a cache outage degrades
    to refreshing anyway. A provider outage leaves the last known state in
    place rather than pretending setup failed.
    """

    key = f"payout_setup_refresh:{account.pk}:{int(left_form)}"
    try:
        if not cache.add(key, 1, timeout=_REFRESH_COOLDOWN_SECONDS):
            return account
    except Exception:  # noqa: BLE001 - the cache is not a correctness gate
        logger.warning("finance.payout_setup_cooldown_unavailable")
    try:
        refreshed, _ = refresh_account(account)
        return refreshed
    except (ProviderError, ValidationError, PermissionDenied):
        logger.warning("finance.payout_setup_refresh_failed")
        return account


def _open_with_state(request: HttpRequest, lang: str) -> HttpResponse:
    state = request.GET.get("state", "")
    try:
        payload = read_onboarding_state(state, purpose=STATE_OPEN)
        method, account = resolve_state_account(payload)
    except ValidationError:
        return _render_page(request, lang, "expired", status=400)

    digest = hashlib.sha256(state.encode("utf-8")).hexdigest()
    claim_key = f"payout_setup_open:{digest}"
    try:
        claimed = cache.add(claim_key, 1, timeout=state_ttl(STATE_OPEN) + 60)
    except Exception:  # noqa: BLE001 - fail closed when the cache cannot answer
        logger.warning("finance.payout_setup_open_cache_unavailable")
        return _render_page(request, lang, "error", status=503)

    if not claimed:
        try:
            _, cookie_account = resolve_state_account(_read_page_cookie(request))
        except ValidationError:
            return _render_page(request, lang, "expired", status=400)
        if cookie_account.pk != account.pk:
            return _render_page(request, lang, "expired", status=400)

    page_state = sign_onboarding_state(
        user=account.traveler,
        method=method,
        account=account,
        purpose=STATE_PAGE,
    )
    path = reverse("payout-stripe-setup")
    chosen_lang = request.GET.get("lang", "")
    target = f"{path}?lang={chosen_lang}" if chosen_lang in LANGUAGES else path
    response = HttpResponseRedirect(target)
    response.set_cookie(
        SETUP_COOKIE_NAME,
        page_state,
        max_age=state_ttl(STATE_PAGE),
        path=path,
        secure=bool(settings.SESSION_COOKIE_SECURE),
        httponly=True,
        samesite="Lax",
    )
    return response


def _handle_get(request: HttpRequest) -> HttpResponse:
    lang = _language(request)
    limit = _check_throttle(request, PayoutSetupPageThrottle)
    if limit == "throttled":
        return _render_page(request, lang, "error", status=429)
    if limit == "unavailable":
        return _render_page(request, lang, "error", status=503)

    if "state" in request.GET:
        return _open_with_state(request, lang)

    try:
        _, account = resolve_state_account(_read_page_cookie(request))
    except ValidationError:
        return _render_page(request, lang, "expired", status=400)

    if request.GET.get("failed") == "1":
        return _render_page(request, lang, "error")

    left_form = request.GET.get("left") == "1"
    account = _refresh_account_cooled(account, left_form=left_form)
    screen = setup_state(account, left_form=left_form)
    return _render_page(
        request,
        lang,
        screen,
        bank_currency=payout_currency(account_country(account)),
    )


def _handle_post(request: HttpRequest) -> HttpResponse:
    limit = _check_throttle(request, PayoutSetupSecretThrottle)
    if limit == "throttled":
        return JsonResponse({"code": "throttled"}, status=429)
    if limit == "unavailable":
        return JsonResponse({"code": "setup_unavailable"}, status=503)

    try:
        secret = setup_form_secret(_read_page_cookie(request))
    except ConnectUnavailable:
        return JsonResponse({"code": "setup_unavailable"}, status=503)
    except (ValidationError, PermissionDenied):
        # One answer for every refusal: the app says what changed, this page does not.
        return JsonResponse({"code": "setup_link_expired"}, status=400)
    except ProviderError as exc:
        logger.warning("finance.payout_setup_provider_error code=%s", exc.code)
        return JsonResponse({"code": "stripe_unavailable"}, status=502)
    return JsonResponse({"client_secret": secret})


# HEAD is refused: a link checker's HEAD would spend the address's single use.
@require_http_methods(["GET", "POST"])
def payout_setup_page(request: HttpRequest) -> HttpResponse:
    """Open the payout setup page safely (GET) or hand out its form secret (POST)."""

    handle = _handle_post if request.method == "POST" else _handle_get
    return _apply_setup_headers(handle(request))
