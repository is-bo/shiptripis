"""One plain-language guide for Stripe Connect requirements, for travelers and staff.

Every raw Stripe requirement key and verification error code passes through this
module before reaching a traveler surface or the staff console. Unknown values
map to ``other``; provider prose is never accepted or returned.
"""

from __future__ import annotations

import hashlib
import json
from datetime import datetime

from apps.finance.payout_accounts import (
    REQUIREMENTS_BLOCKING_REASONS,
    STATUS_SETUP_REQUIRED,
    evaluate_readiness,
)

#: Stable item vocabulary exposed to travelers, web pages and staff.
ITEM_CODES: tuple[str, ...] = (
    "name",
    "birth_date",
    "address",
    "phone",
    "email",
    "id_number",
    "id_document",
    "address_document",
    "selfie_check",
    "bank_account",
    "agreement",
    "business_details",
    "other",
)
_ITEM_ORDER = {code: index for index, code in enumerate(ITEM_CODES)}

#: Stable problem vocabulary when Stripe reports an error on a requirement.
PROBLEM_CODES: tuple[str, ...] = (
    "unreadable",
    "expired",
    "does_not_match",
    "missing",
    "not_accepted",
    "other",
)
_PROBLEM_ORDER = {code: index for index, code in enumerate(PROBLEM_CODES)}

_NAME_SEGMENTS = frozenset(
    {
        "first_name",
        "last_name",
        "maiden_name",
        "first_name_kana",
        "last_name_kana",
        "first_name_kanji",
        "last_name_kanji",
        "full_name",
    }
)
_ID_NUMBER_SEGMENTS = frozenset(
    {
        "id_number",
        "id_number_secondary",
        "ssn_last_4",
        "tax_id",
        "registration_number",
        "vat_id",
    }
)

ITEM_LABELS: dict[str, dict[str, str]] = {
    "en": {
        "name": "Your name",
        "birth_date": "Your date of birth",
        "address": "Your address",
        "phone": "Your phone number",
        "email": "Your email address",
        "id_number": "Your ID or tax number",
        "id_document": "Your ID document",
        "address_document": "Proof of address",
        "selfie_check": "A quick selfie check",
        "bank_account": "Your bank account",
        "agreement": "Stripe's agreement",
        "business_details": "Your activity details",
        "other": "More information",
    },
    "fr": {
        "name": "Votre nom",
        "birth_date": "Votre date de naissance",
        "address": "Votre adresse",
        "phone": "Votre numéro de téléphone",
        "email": "Votre adresse e-mail",
        "id_number": "Votre numéro d’identité ou fiscal",
        "id_document": "Votre pièce d’identité",
        "address_document": "Un justificatif de domicile",
        "selfie_check": "Une vérification par selfie",
        "bank_account": "Votre compte bancaire",
        "agreement": "L’accord Stripe",
        "business_details": "Les détails de votre activité",
        "other": "Une autre information",
    },
    "ar": {
        "name": "اسمك",
        "birth_date": "تاريخ ميلادك",
        "address": "عنوانك",
        "phone": "رقم هاتفك",
        "email": "بريدك الإلكتروني",
        "id_number": "رقم هويتك أو رقمك الضريبي",
        "id_document": "وثيقة هويتك",
        "address_document": "إثبات العنوان",
        "selfie_check": "التحقق بصورة شخصية",
        "bank_account": "حسابك المصرفي",
        "agreement": "اتفاقية Stripe",
        "business_details": "تفاصيل نشاطك",
        "other": "معلومات إضافية",
    },
}

PROBLEM_LABELS: dict[str, dict[str, str]] = {
    "en": {
        "unreadable": "Not clear enough to read",
        "expired": "Expired",
        "does_not_match": "Does not match your details",
        "missing": "Incomplete or missing",
        "not_accepted": "Not accepted",
        "other": "Needs to be updated",
    },
    "fr": {
        "unreadable": "Difficile à lire",
        "expired": "Expiré",
        "does_not_match": "Ne correspond pas à vos informations",
        "missing": "Incomplet ou manquant",
        "not_accepted": "Non accepté",
        "other": "À mettre à jour",
    },
    "ar": {
        "unreadable": "غير واضح بما يكفي للقراءة",
        "expired": "منتهي الصلاحية",
        "does_not_match": "لا يطابق بياناتك",
        "missing": "ناقص أو غير مكتمل",
        "not_accepted": "غير مقبول",
        "other": "يحتاج إلى تحديث",
    },
}


def requirement_item(code: object) -> str:
    """Turn one raw Stripe requirement code into a stable Wassla item code."""

    if not isinstance(code, str):
        return "other"
    raw = code.strip().lower()
    if not raw:
        return "other"
    parts = [part for part in raw.split(".") if part]
    if not parts:
        return "other"
    last = parts[-1]

    if raw == "external_account" or raw.startswith("external_account."):
        return "bank_account"
    if raw == "tos_acceptance" or raw.startswith("tos_acceptance."):
        return "agreement"
    if "liveness" in raw or "selfie" in raw:
        return "selfie_check"
    if "additional_document" in raw or "proof_of_address" in raw:
        return "address_document"
    if "verification.document" in raw or (
        len(parts) >= 2 and parts[-2] == "verification" and parts[-1] == "document"
    ):
        return "id_document"
    if last in _NAME_SEGMENTS or raw in {"individual.name", "company.name"}:
        return "name"
    if "dob" in parts:
        return "birth_date"
    if any(part in {"address", "address_kana", "address_kanji"} for part in parts):
        return "address"
    if last == "phone" or raw in {"phone", "business_profile.support_phone"}:
        return "phone"
    if last == "email" or raw in {"email", "business_profile.support_email"}:
        return "email"
    if last in _ID_NUMBER_SEGMENTS:
        return "id_number"
    if (
        raw == "business_type"
        or raw.startswith("business_profile.")
        or raw.startswith("company.")
        or raw.startswith("settings.payments.")
    ):
        return "business_details"
    return "other"


def error_problem(code: object) -> str:
    """Turn one raw Stripe requirement error code into a stable problem code."""

    if not isinstance(code, str):
        return "other"
    raw = code.strip().lower()
    if not raw:
        return "other"
    if "expired" in raw:
        return "expired"
    if "missing" in raw or "not_uploaded" in raw:
        return "missing"
    if any(
        marker in raw
        for marker in (
            "not_readable",
            "unreadable",
            "corrupt",
            "blur",
            "glare",
            "greyscale",
            "grayscale",
            "incomplete",
            "too_large",
            "failed_copy",
        )
    ):
        return "unreadable"
    if any(
        marker in raw
        for marker in (
            "mismatch",
            "match",
            "keyed_identity",
            "invalid_dob",
            "invalid_street_address",
            "invalid_address",
            "invalid_phone",
            "invalid_email",
            "invalid_value",
        )
    ):
        return "does_not_match"
    if any(
        marker in raw
        for marker in (
            "not_supported",
            "not_signed",
            "not_accepted",
            "fraudulent",
            "manipulated",
            "denylisted",
            "rejected",
            "invalid_tos",
            "invalid_representative",
            "invalid_product_description",
            "invalid_statement_descriptor",
            "invalid_url",
            "verification_document_invalid",
            "verification_document_failed",
            "verification_failed",
        )
    ):
        return "not_accepted"
    return "other"


def guide_items(
    *,
    currently_due=(),
    past_due=(),
    future_due=(),
    errors=(),
) -> list[dict[str, str | None]]:
    """Build the deduplicated, allowlisted item list for one account."""

    problems: dict[str, str | None] = {}
    for collection in (currently_due, past_due, future_due):
        if not isinstance(collection, (list, tuple)):
            continue
        for code in collection:
            item = requirement_item(code)
            problems.setdefault(item, None)

    if isinstance(errors, (list, tuple)):
        for entry in errors:
            if not isinstance(entry, dict):
                continue
            raw_req = entry.get("requirement")
            raw_code = entry.get("code")
            if not raw_req and not raw_code:
                continue
            item = requirement_item(raw_req)
            problem = error_problem(raw_code)
            existing = problems.get(item)
            if existing is None or (
                existing == "other" and problem != "other"
            ) or (
                existing != "other"
                and problem != "other"
                and _PROBLEM_ORDER[problem] < _PROBLEM_ORDER[existing]
            ):
                problems[item] = problem

    return [
        {"code": item, "problem": problems[item]}
        for item in sorted(problems, key=lambda key: _ITEM_ORDER[key])
    ]


def effective_deadline(account) -> datetime | None:
    """Earliest active requirements deadline across current and future sets."""

    if account is None:
        return None
    deadlines = [
        value
        for value in (
            getattr(account, "requirements_deadline", None),
            getattr(account, "future_requirements_deadline", None),
        )
        if value is not None
    ]
    return min(deadlines) if deadlines else None


def payouts_paused_for_requirements(account, *, verdict=None) -> bool:
    """Whether missing information stops Wassla from paying this account."""

    if (
        account is None
        or not getattr(account, "details_submitted", False)
        or not getattr(account, "setup_completed_at", None)
    ):
        return False
    if verdict is None:
        verdict = evaluate_readiness(account)
    return (
        verdict.status == STATUS_SETUP_REQUIRED
        and verdict.reason in REQUIREMENTS_BLOCKING_REASONS
    )


def account_requirements(account, *, verdict=None) -> dict:
    """Safe, allowlisted requirements summary for the app, web and staff surfaces."""

    if account is None or not getattr(account, "details_submitted", False):
        return {"items": [], "deadline": None, "payouts_paused": False}
    items = guide_items(
        currently_due=getattr(account, "requirement_codes", None) or (),
        past_due=getattr(account, "past_due_codes", None) or (),
        future_due=getattr(account, "future_requirement_codes", None) or (),
        errors=getattr(account, "requirement_errors", None) or (),
    )
    return {
        "items": [{"code": entry["code"], "problem": entry["problem"]} for entry in items],
        "deadline": effective_deadline(account),
        "payouts_paused": payouts_paused_for_requirements(account, verdict=verdict),
    }


def guide_lines(account, *, lang: str = "en") -> list[dict[str, str]]:
    """Plain-language rows for one account, in English, French or Arabic."""

    language = lang if lang in ITEM_LABELS else "en"
    items_copy = ITEM_LABELS[language]
    problems_copy = PROBLEM_LABELS[language]
    rows = []
    for entry in account_requirements(account)["items"]:
        code = entry["code"]
        problem = entry["problem"]
        rows.append(
            {
                "code": code,
                "label": items_copy[code],
                "problem": problem or "",
                "problem_label": problems_copy[problem] if problem else "",
            }
        )
    return rows


def staff_requirements_summary(account, *, limit: int = 3) -> list[str]:
    """Plain English summary lines for the staff console, never raw Stripe codes."""

    lines = []
    for row in guide_lines(account, lang="en")[:limit]:
        if row["problem_label"]:
            lines.append(f"{row['label']} ({row['problem_label'].lower()})")
        else:
            lines.append(row["label"])
    return lines


def request_key(items: list[dict], deadline: datetime | None) -> str:
    """Stable digest of one Stripe information request for deduplicating alerts."""

    payload = {
        "items": [entry["code"] for entry in items],
        "deadline": deadline.isoformat() if deadline else None,
    }
    return hashlib.sha256(
        json.dumps(payload, sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()


def resend_requirements_notice(account, *, now: datetime | None = None) -> str:
    """Resend the current requirements notice once for ``now`` with its own key."""

    from django.utils import timezone

    from apps.finance.payout_accounts import _notify_requirements_stage

    sent_at = now or timezone.now()
    reqs = account_requirements(account, verdict=evaluate_readiness(account, now=sent_at))
    if not reqs["items"] and not reqs["payouts_paused"]:
        raise ValueError("This payout account has no missing information.")
    stage = "paused" if reqs["payouts_paused"] else "requested"
    state = account.requirements_notice_state or {}
    episode = int(state.get("episode") or 0)
    key = hashlib.sha256(
        f"staff_resend:{account.public_reference}:{sent_at.isoformat()}".encode()
    ).hexdigest()
    _notify_requirements_stage(
        account,
        stage=stage,
        episode=episode,
        req_key=key,
        deadline=reqs["deadline"],
    )
    return stage
