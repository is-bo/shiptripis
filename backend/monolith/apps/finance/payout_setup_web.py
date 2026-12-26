"""Copy, state decision, context and views for the payout setup page.

This module owns the words, screen choice, safe opening, account creation,
email confirmation and form-secret handoff for Stripe's embedded payout page.
The screen and form mode are decided strictly from the server's own rows,
never from a query parameter or from the fact that the person left the form.

No account data enters the rendered context: not a name, email, id, country,
amount or bank.
"""

from __future__ import annotations

from datetime import UTC, datetime
import hashlib
import json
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
from django.utils import timezone
from django.views.decorators.http import require_http_methods
from rest_framework.throttling import AnonRateThrottle

from apps.core.locale_format import MONTHS

from .guest_web import LANGUAGE_NAMES, LANGUAGES, _language, stripe_fonts
from .payment_return_web import APP_LINK
from .payout_accounts import (
    REVIEW_DISABLED_REASONS,
    STATE_OPEN,
    STATE_PAGE,
    STATUS_NEEDS_ATTENTION,
    STATUS_SETUP_REQUIRED,
    STATUS_UNAVAILABLE,
    STRIPE_CONNECTED_ACCOUNT_AGREEMENT_URL,
    AccountKeptProviderError,
    AccountTokenInvalid,
    ChangeConfirmationRequired,
    ConnectUnavailable,
    FormUnavailable,
    SetupInProgress,
    _destination_of,
    _method_for,
    account_country,
    confirm_payout_change_code,
    decide_form_session,
    ensure_account,
    evaluate_readiness,
    has_valid_change_confirmation,
    payout_currency,
    read_onboarding_state,
    refresh_account,
    request_payout_change_code,
    resolve_state,
    setup_form_session,
    sign_onboarding_state,
    standing_accounts,
    state_ttl,
)
from .payout_requirements import account_requirements, guide_lines
from .providers.base import ProviderError
from .providers.stripe_connect import is_valid_account_token

logger = logging.getLogger(__name__)

SETUP_COOKIE_NAME = "wassla_payout_setup"
_REFRESH_COOLDOWN_SECONDS = 15
_MAX_POST_BYTES = 4096

SETUP_STATES = (
    "start",
    "missing",
    "manage",
    "confirm_code",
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
        "iban_hint": "Your IBAN goes straight to Stripe. Wassla never sees it.",
        "bank_hint": (
            "Your bank details go straight to Stripe. Wassla never sees them."
        ),
        "agreement_prefix": "By continuing, you accept Stripe's",
        "agreement_link": "Connected Account Agreement",
        "start_continue": "Continue",
        "form_lang_label": "Form language",
        "glossary_title": "Form word meanings",
        "glossary_fr_heading": "French",
        "glossary_en_heading": "English",
        "missing_title": "Something is missing",
        "missing_body": "Stripe asks for it here. The rest is saved.",
        "missing_deadline": "Needed by {date}.",
        "missing_deadline_passed": "Deadline passed on {date}.",
        "missing_payouts_paused": "Payouts are paused until this is updated.",
        "missing_payouts_active_until": "Payouts continue normally until then.",
        "missing_payouts_active": "Payouts are not paused.",
        "manage_title": "Your payout account",
        "manage_body": "Update your bank account or details below.",
        "change_details": "Change my bank account or details",
        "confirm_code_title": "Check it's you",
        "confirm_code_body": (
            "To change your bank account or details, we'll send a 6-digit "
            "code to:"
        ),
        "send_code": "Send code",
        "resend_code": "Send a new code",
        "resend_wait": "Send a new code ({seconds}s)",
        "code_label": "6-digit code",
        "code_submit": "Confirm",
        "code_sent": (
            "We sent a 6-digit code to your email. It works for 10 minutes."
        ),
        "code_incomplete": "Enter all 6 digits from the email.",
        "code_invalid": (
            "That code is wrong. Check the latest email and try again."
        ),
        "code_expired": "That code has expired. Send a new code below.",
        "code_too_many_tries": (
            "Too many tries. Ask for a new code or wait a moment."
        ),
        "code_no_connection": (
            "No connection. Check your internet and try again."
        ),
        "code_error": "Could not send or check the code right now. Try again.",
        "code_session_expired": (
            "Your 15-minute confirmation ended. Send a new code to continue."
        ),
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
        "iban_hint": (
            "Votre IBAN va directement à Stripe. Wassla ne le voit pas."
        ),
        "bank_hint": (
            "Vos coordonnées bancaires vont directement à Stripe. Wassla ne "
            "les voit pas."
        ),
        "agreement_prefix": "En continuant, vous acceptez le",
        "agreement_link": "Contrat de compte connecté Stripe",
        "start_continue": "Continuer",
        "form_lang_label": "Langue du formulaire",
        "glossary_title": "Sens des mots du formulaire",
        "glossary_fr_heading": "En français",
        "glossary_en_heading": "En anglais",
        "missing_title": "Il manque une information",
        "missing_body": "Stripe vous la demande ici. Le reste est gardé.",
        "missing_deadline": "À fournir avant le {date}.",
        "missing_deadline_passed": "Date limite dépassée le {date}.",
        "missing_payouts_paused": (
            "Vos versements sont en pause jusqu’à la mise à jour."
        ),
        "missing_payouts_active_until": (
            "Vos versements continuent normalement jusque-là."
        ),
        "missing_payouts_active": "Vos versements ne sont pas en pause.",
        "manage_title": "Votre compte de versement",
        "manage_body": (
            "Modifiez votre compte bancaire ou vos informations ci-dessous."
        ),
        "change_details": "Modifier mon compte bancaire ou mes informations",
        "confirm_code_title": "Vérifions que c’est bien vous",
        "confirm_code_body": (
            "Pour modifier votre compte bancaire ou vos informations, nous "
            "enverrons un code à 6 chiffres à :"
        ),
        "send_code": "Envoyer le code",
        "resend_code": "Renvoyer un code",
        "resend_wait": "Renvoyer un code ({seconds} s)",
        "code_label": "Code à 6 chiffres",
        "code_submit": "Confirmer",
        "code_sent": (
            "Nous avons envoyé un code à 6 chiffres par e-mail. Il est "
            "valable 10 minutes."
        ),
        "code_incomplete": "Saisissez les 6 chiffres reçus par e-mail.",
        "code_invalid": (
            "Ce code est incorrect. Vérifiez le dernier e-mail et réessayez."
        ),
        "code_expired": (
            "Ce code a expiré. Demandez un nouveau code ci-dessous."
        ),
        "code_too_many_tries": (
            "Trop d’essais. Demandez un nouveau code ou patientez un instant."
        ),
        "code_no_connection": (
            "Pas de connexion. Vérifiez votre connexion et réessayez."
        ),
        "code_error": (
            "Impossible d’envoyer ou de vérifier le code pour le moment. "
            "Réessayez."
        ),
        "code_session_expired": (
            "Votre confirmation de 15 minutes a pris fin. Demandez un "
            "nouveau code pour continuer."
        ),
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
        "iban_hint": "يصل رقم حسابك إلى Stripe مباشرة. لا تراه Wassla.",
        "bank_hint": (
            "تصل بيانات حسابك المصرفي إلى Stripe مباشرة. لا تراها Wassla."
        ),
        "agreement_prefix": "بالمتابعة، فإنك توافق على",
        "agreement_link": "اتفاقية الحساب المتصل من Stripe",
        "start_continue": "متابعة",
        "form_lang_label": "لغة النموذج",
        "glossary_title": "معاني كلمات النموذج",
        "glossary_fr_heading": "الفرنسية",
        "glossary_en_heading": "الإنجليزية",
        "missing_title": "هناك معلومة ناقصة",
        "missing_body": "تطلبها منك Stripe هنا. الباقي محفوظ.",
        "missing_deadline": "مطلوب قبل {date}.",
        "missing_deadline_passed": "انتهى الموعد النهائي في {date}.",
        "missing_payouts_paused": (
            "تحويل أرباحك متوقف مؤقتًا حتى يتم التحديث."
        ),
        "missing_payouts_active_until": (
            "تستمر تحويلاتك كالمعتاد حتى ذلك الحين."
        ),
        "missing_payouts_active": "تحويل أرباحك ليس متوقفًا.",
        "manage_title": "حساب استلام أرباحك",
        "manage_body": "حدّث حسابك المصرفي أو بياناتك أدناه.",
        "change_details": "تغيير حسابي المصرفي أو بياناتي",
        "confirm_code_title": "لنتأكد من هويتك",
        "confirm_code_body": (
            "لتغيير حسابك المصرفي أو بياناتك، سنرسل رمزًا من 6 أرقام إلى:"
        ),
        "send_code": "إرسال الرمز",
        "resend_code": "إرسال رمز جديد",
        "resend_wait": "إرسال رمز جديد ({seconds} ث)",
        "code_label": "رمز من 6 أرقام",
        "code_submit": "تأكيد",
        "code_sent": (
            "أرسلنا رمزًا من 6 أرقام إلى بريدك الإلكتروني. وهو صالح لمدة "
            "10 دقائق."
        ),
        "code_incomplete": "أدخل الأرقام الستة من الرسالة.",
        "code_invalid": (
            "هذا الرمز غير صحيح. تحقّق من آخر رسالة وحاول مجددًا."
        ),
        "code_expired": "انتهت صلاحية هذا الرمز. اطلب رمزًا جديدًا أدناه.",
        "code_too_many_tries": (
            "محاولات كثيرة. اطلب رمزًا جديدًا أو انتظر قليلًا."
        ),
        "code_no_connection": (
            "لا يوجد اتصال. تحقّق من الإنترنت وحاول مجددًا."
        ),
        "code_error": "تعذّر إرسال الرمز أو التحقق منه الآن. حاول مجددًا.",
        "code_session_expired": (
            "انتهت صلاحية التأكيد (15 دقيقة). اطلب رمزًا جديدًا للمتابعة."
        ),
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

#: Word lists shown only in Arabic on form screens.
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
_FORM_STATES = frozenset({"start", "missing", "manage"})


def _js_component(component: str) -> str:
    return "account-management" if component == "account_management" else "account-onboarding"


def setup_state(account, *, left_form: bool) -> str:
    """Choose the base page state from the server's account row alone.

    Order matters: problem states outrank incomplete details; unsubmitted
    details (even with a pending capability) outrank `missing` so the person
    is offered the form rather than told Stripe is checking; and once setup
    is submitted, any due current, past or future item opens `missing` even
    while Stripe is still allowing payouts.
    """

    if account is None:
        return "start"
    verdict = evaluate_readiness(account)
    if verdict.status in (STATUS_NEEDS_ATTENTION, STATUS_UNAVAILABLE):
        return "problem"
    if not account.details_submitted:
        return "unfinished" if left_form else "start"
    has_items = bool(
        account.requirement_codes
        or account.past_due_codes
        or account.future_requirement_codes
    )
    if verdict.status == STATUS_SETUP_REQUIRED or (
        has_items and account.disabled_reason not in REVIEW_DISABLED_REASONS
    ):
        return "missing"
    if verdict.ready:
        return "ready"
    return "checking"


def _form_locale(lang: str) -> str:
    return "en" if lang == "en" else "fr"


def _masked_email(address: str) -> str:
    name, _, domain = (address or "").strip().partition("@")
    return f"{name[:1]}•••@{domain}" if name and domain else ""


def _format_deadline(value: datetime | None, lang: str) -> str:
    if value is None or value.tzinfo is None:
        return ""
    utc = value.astimezone(UTC)
    return f"{utc.day} {MONTHS[lang][utc.month - 1]} {utc.year}"


def setup_context(
    lang: str,
    state: str,
    *,
    nonce: str = "",
    page_data: dict | None = None,
    retry_href: str = "",
    bank_currency: str = "",
    needs_account: bool = False,
    can_manage: bool = False,
    requirement_items: list[dict[str, str]] | None = None,
    requirements_deadline: datetime | None = None,
    payouts_paused: bool = False,
    payouts_active: bool = False,
    masked_email: str = "",
    code_reason: str = "",
    query_suffix: str = "",
) -> dict:
    """Build the template context with no account data except the masked email on `confirm_code`."""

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

    deadline_text = ""
    payout_status_text = ""
    paused = False
    if state == "missing":
        paused = bool(payouts_paused)
        formatted_deadline = _format_deadline(requirements_deadline, lang)
        deadline_is_past = bool(
            formatted_deadline and requirements_deadline <= timezone.now()
        )
        if formatted_deadline:
            key = "missing_deadline_passed" if deadline_is_past else "missing_deadline"
            deadline_text = t[key].format(date=formatted_deadline)
        if paused:
            payout_status_text = t["missing_payouts_paused"]
        elif payouts_active and formatted_deadline and not deadline_is_past:
            payout_status_text = t["missing_payouts_active_until"]
        elif payouts_active:
            payout_status_text = t["missing_payouts_active"]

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
                "href": f"?lang={code}{query_suffix}",
            }
            for code in LANGUAGES
        ],
        "app_link": APP_LINK,
        "csp_nonce": nonce,
        "referrer_policy": "strict-origin",
        "page_data": page_data,
        "retry_href": retry_href,
        "needs_account": needs_account,
        "agreement_url": STRIPE_CONNECTED_ACCOUNT_AGREEMENT_URL,
        "can_manage": can_manage,
        "manage_href": f"?view=manage&lang={lang}",
        "requirement_items": list(requirement_items or ()),
        "payouts_paused": paused,
        "deadline_text": deadline_text,
        "payout_status_text": payout_status_text,
        "masked_email": _masked_email(masked_email) if state == "confirm_code" else "",
        "code_reason_text": (
            t["code_session_expired"]
            if state == "confirm_code" and code_reason == "expired"
            else ""
        ),
    }
    if lang == "ar" and state in _FORM_STATES:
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
    response["X-Robots-Tag"] = "noindex"
    return response


def _csp(nonce: str) -> str:
    return (
        "default-src 'none'; "
        f"script-src 'nonce-{nonce}' https://connect-js.stripe.com https://js.stripe.com; "
        "frame-src https://connect-js.stripe.com https://js.stripe.com; "
        "connect-src 'self' https://api.stripe.com; "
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


def _set_page_cookie(response: HttpResponse, page_state: str) -> None:
    path = reverse("payout-stripe-setup")
    response.set_cookie(
        SETUP_COOKIE_NAME,
        page_state,
        max_age=state_ttl(STATE_PAGE),
        path=path,
        secure=bool(settings.SESSION_COOKIE_SECURE),
        httponly=True,
        samesite="Lax",
    )


def _render_page(
    request: HttpRequest,
    lang: str,
    state: str,
    *,
    status: int = 200,
    bank_currency: str = "",
    needs_account: bool = False,
    can_manage: bool = False,
    requirement_items: list[dict[str, str]] | None = None,
    requirements_deadline: datetime | None = None,
    payouts_paused: bool = False,
    payouts_active: bool = False,
    masked_email: str = "",
    code_reason: str = "",
    requested_view: str = "",
    include_future_requirements: bool = False,
) -> HttpResponse:
    page_data = None
    next_suffix = "&view=manage" if requested_view == "manage" else ""
    query_parts = []
    if requested_view == "manage":
        query_parts.append("view=manage")
    if state == "confirm_code" and code_reason == "expired":
        query_parts.append("reason=expired")
    query_suffix = ("&" + "&".join(query_parts)) if query_parts else ""
    if state in _FORM_STATES:
        key = str(getattr(settings, "STRIPE_PUBLISHABLE_KEY", "") or "").strip()
        if not key:
            state, status = "error", 503
            needs_account = False
        else:
            form_locale = _form_locale(lang)
            page_data = {
                "key": key,
                "locale": form_locale,
                "url": reverse("payout-stripe-setup"),
                "lang": lang,
                "fonts": stripe_fonts(request, form_locale),
                "needs_account": needs_account,
                "view": "manage" if state == "manage" else "",
                "component": (
                    "account-management"
                    if state == "manage"
                    else "account-onboarding"
                ),
                "include_future_requirements": bool(
                    state == "missing" and include_future_requirements
                ),
            }
    elif state == "confirm_code":
        t = SETUP_COPY[lang]
        page_data = {
            "url": reverse("payout-stripe-setup"),
            "lang": lang,
            "next_url": f"?lang={lang}{next_suffix}",
            "resend_seconds": 60,
            "texts": {
                "code_sent": t["code_sent"],
                "code_incomplete": t["code_incomplete"],
                "code_invalid": t["code_invalid"],
                "code_expired": t["code_expired"],
                "code_too_many_tries": t["code_too_many_tries"],
                "code_no_connection": t["code_no_connection"],
                "code_error": t["code_error"],
                "resend_code": t["resend_code"],
                "resend_wait": t["resend_wait"],
            },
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
            retry_href="" if "state" in request.GET else f"?lang={lang}{next_suffix}",
            bank_currency=bank_currency,
            needs_account=needs_account,
            can_manage=can_manage,
            requirement_items=requirement_items,
            requirements_deadline=requirements_deadline,
            payouts_paused=payouts_paused,
            payouts_active=payouts_active,
            masked_email=masked_email,
            code_reason=code_reason,
            query_suffix=query_suffix,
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
        method, declaration, account = resolve_state(payload)
    except ValidationError:
        return _render_page(request, lang, "expired", status=400)

    digest = hashlib.sha256(state.encode("utf-8")).hexdigest()
    claim_key = f"payout_setup_open:{digest}"
    try:
        claimed = cache.add(claim_key, 1, timeout=state_ttl(STATE_OPEN) + 60)
    except Exception:  # noqa: BLE001 - fail closed when the cache cannot answer
        logger.warning("finance.payout_setup_open_cache_unavailable")
        return _render_page(request, lang, "error", status=503)

    preserved_confirmation = ""
    if not claimed:
        try:
            cookie_payload = _read_page_cookie(request)
            cookie_method, cookie_declaration, cookie_account = resolve_state(
                cookie_payload
            )
        except ValidationError:
            return _render_page(request, lang, "expired", status=400)
        same_binding = (
            cookie_method.pk == method.pk
            and cookie_declaration.pk == declaration.pk
            and (cookie_account.pk if cookie_account else None)
            == (account.pk if account else None)
        )
        if not same_binding:
            return _render_page(request, lang, "expired", status=400)
        if account is not None and has_valid_change_confirmation(
            cookie_payload.get("cc", ""), user=method.traveler, account=account
        ):
            preserved_confirmation = cookie_payload.get("cc", "")

    page_state = sign_onboarding_state(
        user=method.traveler,
        method=method,
        declaration=declaration,
        account=account,
        purpose=STATE_PAGE,
        change_confirmation=preserved_confirmation,
    )
    path = reverse("payout-stripe-setup")
    chosen_lang = request.GET.get("lang", "")
    target = f"{path}?lang={chosen_lang}" if chosen_lang in LANGUAGES else path
    response = HttpResponseRedirect(target)
    _set_page_cookie(response, page_state)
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
        cookie_payload = _read_page_cookie(request)
        method, declaration, account = resolve_state(cookie_payload)
    except ValidationError:
        return _render_page(request, lang, "expired", status=400)

    recovered_account = not cookie_payload["a"] and account is not None

    def _finish(response: HttpResponse) -> HttpResponse:
        if recovered_account:
            _set_page_cookie(
                response,
                sign_onboarding_state(
                    user=method.traveler,
                    method=method,
                    declaration=declaration,
                    account=account,
                    purpose=STATE_PAGE,
                ),
            )
        return response

    if request.GET.get("failed") == "1":
        return _finish(_render_page(request, lang, "error"))

    if account is None:
        return _render_page(
            request,
            lang,
            "start",
            bank_currency=payout_currency(declaration.country),
            needs_account=True,
        )

    left_form = request.GET.get("left") == "1"
    requested_view = "manage" if request.GET.get("view") == "manage" else ""
    code_reason = "expired" if request.GET.get("reason") == "expired" else ""
    account = _refresh_account_cooled(account, left_form=left_form)
    base_screen = setup_state(account, left_form=left_form)
    currency = payout_currency(account_country(account))
    confirmed = has_valid_change_confirmation(
        cookie_payload.get("cc", ""), user=method.traveler, account=account
    )
    reqs = account_requirements(account)
    items = guide_lines(account, lang=lang)
    bank_on_file = bool(account.eur_bank_present and account.external_account_id)

    if base_screen == "problem":
        return _finish(_render_page(request, lang, "problem", bank_currency=currency))

    if requested_view == "manage" and account.details_submitted:
        try:
            decision = decide_form_session(
                account, requested_view="manage", code_confirmed=confirmed
            )
        except FormUnavailable:
            return _finish(
                _render_page(request, lang, "problem", bank_currency=currency)
            )
        screen = "manage" if decision.allowed else "confirm_code"
        return _finish(
            _render_page(
                request,
                lang,
                screen,
                bank_currency=currency,
                requested_view="manage",
                requirement_items=items,
                masked_email=(
                    _masked_email(method.traveler.email)
                    if screen == "confirm_code"
                    else ""
                ),
                code_reason=code_reason if screen == "confirm_code" else "",
            )
        )

    if base_screen in ("start", "missing"):
        try:
            decision = decide_form_session(
                account, requested_view="", code_confirmed=confirmed
            )
        except FormUnavailable:
            return _finish(
                _render_page(request, lang, "problem", bank_currency=currency)
            )
        if not decision.allowed:
            return _finish(
                _render_page(
                    request,
                    lang,
                    "confirm_code",
                    bank_currency=currency,
                    requirement_items=items,
                    masked_email=_masked_email(method.traveler.email),
                    code_reason=code_reason,
                )
            )
        return _finish(
            _render_page(
                request,
                lang,
                base_screen,
                bank_currency=currency,
                can_manage=bool(
                    base_screen == "missing" and account.details_submitted and bank_on_file
                ),
                requirement_items=items if base_screen == "missing" else [],
                requirements_deadline=(
                    reqs["deadline"] if base_screen == "missing" else None
                ),
                payouts_paused=(
                    reqs["payouts_paused"] if base_screen == "missing" else False
                ),
                payouts_active=evaluate_readiness(account).ready,
                include_future_requirements=decision.include_future_requirements,
            )
        )

    return _finish(
        _render_page(
            request,
            lang,
            base_screen,
            bank_currency=currency,
            can_manage=bool(base_screen == "ready" and account.details_submitted),
        )
    )


def _parse_post_body(request: HttpRequest) -> dict:
    content_type = (request.content_type or "").lower()
    if content_type != "application/json":
        if not request.POST and not request.FILES:
            return {"action": "form_secret"}
        raise AccountTokenInvalid("JSON request body required.")
    raw = request.body or b""
    if len(raw) > _MAX_POST_BYTES:
        raise AccountTokenInvalid("Request body is too large.")
    if not raw.strip():
        return {"action": "form_secret"}
    try:
        parsed = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, ValueError):
        raise AccountTokenInvalid("Malformed JSON request.") from None
    if not isinstance(parsed, dict):
        raise AccountTokenInvalid("Request body must be a JSON object.")
    action = parsed.get("action")
    if action is None:
        action = "create_account" if "account_token" in parsed else "form_secret"
    if not isinstance(action, str):
        raise AccountTokenInvalid("Invalid action.")
    allowed_keys = {
        "form_secret": {"action", "view"},
        "create_account": {"action", "account_token"},
        "send_code": {"action"},
        "confirm_code": {"action", "code"},
    }.get(action)
    if allowed_keys is None or set(parsed) - allowed_keys:
        raise AccountTokenInvalid("Unsupported action or fields.")
    return {**parsed, "action": action}


def _handle_post(request: HttpRequest) -> HttpResponse:
    limit = _check_throttle(request, PayoutSetupSecretThrottle)
    if limit == "throttled":
        return JsonResponse({"code": "throttled"}, status=429)
    if limit == "unavailable":
        return JsonResponse({"code": "setup_unavailable"}, status=503)

    try:
        body = _parse_post_body(request)
    except AccountTokenInvalid:
        return JsonResponse({"code": "invalid_request"}, status=400)

    try:
        cookie_payload = _read_page_cookie(request)
    except ValidationError:
        return JsonResponse({"code": "setup_link_expired"}, status=400)

    action = body["action"]

    if action == "send_code":
        try:
            request_payout_change_code(cookie_payload)
        except ConnectUnavailable:
            return JsonResponse({"code": "setup_unavailable"}, status=503)
        except (ValidationError, PermissionDenied):
            return JsonResponse({"code": "setup_link_expired"}, status=400)
        return JsonResponse({"code": "code_sent"})

    if action == "confirm_code":
        try:
            confirmed = confirm_payout_change_code(
                cookie_payload, code=body.get("code", "")
            )
        except ConnectUnavailable:
            return JsonResponse({"code": "setup_unavailable"}, status=503)
        except (ValidationError, PermissionDenied):
            return JsonResponse({"code": "setup_link_expired"}, status=400)
        if confirmed is None:
            return JsonResponse({"code": "code_invalid"}, status=400)
        method, declaration, account, grant = confirmed
        page_state = sign_onboarding_state(
            user=method.traveler,
            method=method,
            declaration=declaration,
            account=account,
            purpose=STATE_PAGE,
            change_confirmation=grant,
        )
        response = JsonResponse({"confirmed": True})
        _set_page_cookie(response, page_state)
        return response

    if action == "create_account":
        token = body.get("account_token", "")
        if not is_valid_account_token(token):
            return JsonResponse({"code": "invalid_request"}, status=400)
        try:
            method, declaration, existing = resolve_state(cookie_payload)
        except ValidationError:
            return JsonResponse({"code": "setup_link_expired"}, status=400)
        if existing is not None:
            return JsonResponse({"code": "setup_link_expired"}, status=400)
        new_page_state = ""
        try:
            account = ensure_account(
                actor=method.traveler,
                country=declaration.country,
                account_token=token,
            )
            fresh_method = _method_for(method.traveler)
            if fresh_method is None or not _destination_of(fresh_method, account):
                return JsonResponse({"code": "setup_link_expired"}, status=400)
            new_page_state = sign_onboarding_state(
                user=fresh_method.traveler,
                method=fresh_method,
                declaration=fresh_method.current_version,
                account=account,
                purpose=STATE_PAGE,
            )
            secret, decision = setup_form_session(
                read_onboarding_state(new_page_state, purpose=STATE_PAGE),
                requested_view="",
            )
        except ConnectUnavailable:
            return JsonResponse({"code": "setup_unavailable"}, status=503)
        except SetupInProgress:
            return JsonResponse({"code": "setup_in_progress"}, status=409)
        except AccountTokenInvalid:
            return JsonResponse({"code": "invalid_request"}, status=400)
        except ChangeConfirmationRequired:
            response = JsonResponse({"code": "code_required"}, status=403)
            if new_page_state:
                _set_page_cookie(response, new_page_state)
            return response
        except (ValidationError, PermissionDenied):
            return JsonResponse({"code": "setup_link_expired"}, status=400)
        except ProviderError as exc:
            logger.warning("finance.payout_setup_provider_error code=%s", exc.code)
            response = JsonResponse({"code": "stripe_unavailable"}, status=502)
            # If the account was bound before schedule or session failed, move
            # the cookie forward so retrying reuses the bound account.
            if not new_page_state and isinstance(exc, AccountKeptProviderError):
                fresh_method = _method_for(method.traveler)
                bound = standing_accounts(method.traveler_id).first()
                if fresh_method and bound and _destination_of(fresh_method, bound):
                    new_page_state = sign_onboarding_state(
                        user=fresh_method.traveler,
                        method=fresh_method,
                        declaration=fresh_method.current_version,
                        account=bound,
                        purpose=STATE_PAGE,
                    )
            if new_page_state:
                _set_page_cookie(response, new_page_state)
            return response
        response = JsonResponse(
            {
                "client_secret": secret,
                "component": _js_component(decision.component),
            }
        )
        _set_page_cookie(response, new_page_state)
        return response

    # Default: `action == "form_secret"`
    view = body.get("view", "")
    if view not in ("", "manage"):
        return JsonResponse({"code": "invalid_request"}, status=400)
    try:
        secret, decision = setup_form_session(cookie_payload, requested_view=view)
    except ConnectUnavailable:
        return JsonResponse({"code": "setup_unavailable"}, status=503)
    except ChangeConfirmationRequired:
        return JsonResponse({"code": "code_required"}, status=403)
    except (ValidationError, PermissionDenied):
        # One answer for every refusal: the app says what changed, this page does not.
        return JsonResponse({"code": "setup_link_expired"}, status=400)
    except ProviderError as exc:
        logger.warning("finance.payout_setup_provider_error code=%s", exc.code)
        return JsonResponse({"code": "stripe_unavailable"}, status=502)
    return JsonResponse(
        {
            "client_secret": secret,
            "component": _js_component(decision.component),
        }
    )


# HEAD is refused: a link checker's HEAD would spend the address's single use.
@require_http_methods(["GET", "POST"])
def payout_setup_page(request: HttpRequest) -> HttpResponse:
    """Open the payout setup page safely (GET) or serve setup actions (POST)."""

    handle = _handle_post if request.method == "POST" else _handle_get
    return _apply_setup_headers(handle(request))
