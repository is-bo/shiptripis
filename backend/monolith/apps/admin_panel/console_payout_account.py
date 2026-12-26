"""Stripe payout account panel, retirement, reminders and destination review.

For an account opened for the wrong country: Stripe never changes an account's
country, so Finance retires it and the Traveler's next onboarding opens a new
one for the country now declared. The rule, the locks and the audit row live in
`apps.finance.payout_accounts.retire_account`; this view only collects the reason.

For the traveler's Payouts tab, this module reads `evaluate_readiness`,
`account_requirements` and `guide_lines` so support sees plain words, never raw
Stripe fields or bank details.
"""

from __future__ import annotations

from datetime import timedelta

from django import forms
from django.contrib import messages
from django.core.exceptions import PermissionDenied, ValidationError
from django.db import transaction
from django.db.models import Q
from django.shortcuts import get_object_or_404, redirect
from django.urls import reverse
from django.utils import timezone, translation
from django.utils.formats import date_format
from django.views.decorators.http import require_POST

from apps.core import channels
from apps.core.console_icons import FLAGS
from apps.core.redis_bus import idempotent_event_id
from apps.finance.models import (
    FinanceHold,
    Payout,
    PayoutProviderOperation,
    StripePayoutAccount,
)
from apps.finance.payout_accounts import (
    account_country,
    evaluate_readiness,
    mask_account,
    retire_account,
)
from apps.finance.payout_destination import approve_change, review_change
from apps.finance.payout_requirements import (
    account_requirements,
    guide_lines,
    resend_requirements_notice,
)
from apps.notifications.models import Notification, OutboundMessage

from .console_forms import ConsoleForm
from .console_people import _tab_url
from .models import AdminAuditLog
from .people_links import display_name
from .permissions import has_all_admin_permissions
from .services import record_admin_action

REMINDER_ACTION = "payout_account.reminder_sent"
REMINDER_COOLDOWN = timedelta(hours=1)
TIMELINE_LIMIT = 30

_NOTICE_LABELS = {
    "requirements_needed": "Message sent: information needed",
    "requirements_deadline_7d": "Message sent: 7 days left",
    "requirements_deadline_1d": "Message sent: 1 day left",
    "payouts_paused": "Message sent: payouts paused",
    "bank_changed": "Message sent: bank account changed",
}

_AUDIT_ACTIONS = (
    "payout_account.bound",
    "payout_account.change_confirmed",
    "payout_account.bank_changed",
    REMINDER_ACTION,
    "payout_account.retired",
)

_REPLY_LANGS = (
    ("en", "English", "ltr"),
    ("fr", "French", "ltr"),
    ("ar", "Arabic", "rtl"),
)


class PayoutAccountReasonForm(ConsoleForm):
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Recorded in the audit log. The traveler is not shown it.",
    )


def _format_deadline(deadline, lang: str) -> str:
    local = timezone.localtime(deadline)
    with translation.override(lang):
        return date_format(local, "j F Y")


def stripe_state_summary(verdict, *, paused: bool) -> dict[str, str]:
    """One plain sentence for support, from `evaluate_readiness` and pause state."""

    if verdict.reason == "controller_unexpected":
        return {
            "code": "old_kind",
            "label": "Old kind of account: retire it so the traveler can set up again",
            "tone": "bad",
            "icon": "alert",
        }
    if verdict.reason == "compliance_hold":
        return {
            "code": "hold",
            "label": "Payouts are on hold at Wassla.",
            "tone": "bad",
            "icon": "alert",
        }
    if paused:
        return {
            "code": "paused",
            "label": "Stripe needs information. Payouts are paused.",
            "tone": "bad",
            "icon": "alert",
        }
    if verdict.ready:
        return {
            "code": "ready",
            "label": "Can be paid",
            "tone": "ok",
            "icon": "done",
        }
    if verdict.status == "pending_review":
        return {
            "code": "checking",
            "label": "Stripe is checking the details",
            "tone": "on",
            "icon": "clock",
        }
    if verdict.status == "setup_required":
        return {
            "code": "setup_required",
            "label": "Setup not finished",
            "tone": "on",
            "icon": "clock",
        }
    if verdict.reason == "account_disabled":
        return {
            "code": "disabled",
            "label": "Stripe stopped payouts on this account.",
            "tone": "bad",
            "icon": "alert",
        }
    if verdict.status == "needs_attention":
        return {
            "code": "attention",
            "label": "Needs attention before payouts can continue.",
            "tone": "needs",
            "icon": "alert",
        }
    if verdict.reason == "account_replaced":
        return {
            "code": "retired",
            "label": "Retired so the traveler can set up again.",
            "tone": "mute",
            "icon": "off",
        }
    if verdict.reason == "country_unsupported":
        return {
            "code": "unsupported",
            "label": "This country is not supported for Stripe payouts.",
            "tone": "bad",
            "icon": "alert",
        }
    return {
        "code": "unavailable",
        "label": "This account cannot be paid in this environment.",
        "tone": "bad",
        "icon": "alert",
    }


def _reply_lines(lang: str, *, rows: list[dict], deadline, paused: bool) -> list[str]:
    deadline_text = _format_deadline(deadline, lang) if deadline else ""
    if lang == "fr":
        lines = ["Bonjour,"]
        if paused:
            lines.append(
                "Vos versements Wassla sont actuellement suspendus car Stripe a besoin d’informations mises à jour."
            )
        elif deadline_text:
            lines.append(
                f"Stripe a besoin d’une mise à jour sur votre compte de versement Wassla avant le {deadline_text} pour éviter la suspension de vos versements."
            )
        else:
            lines.append(
                "Stripe a besoin d’une mise à jour sur votre compte de versement Wassla."
            )
        if rows:
            lines.append("Ce qu’il manque :")
            for row in rows:
                suffix = f" ({row['problem_label'].lower()})" if row["problem_label"] else ""
                lines.append(f"- {row['label']}{suffix}")
        else:
            lines.append(
                "Ouvrez votre compte de versement dans Wassla pour voir ce qu’il manque."
            )
        lines.append(
            "Pour mettre à jour vos informations, ouvrez Wassla et allez dans Profil → Comment on vous paie."
        )
        lines.append(
            "Merci de ne jamais envoyer de documents, de photos, de numéros d’identité ou de coordonnées bancaires par message ou e-mail. Saisissez-les uniquement dans l’application."
        )
        return lines

    if lang == "ar":
        lines = ["مرحبًا،"]
        if paused:
            lines.append(
                "تم إيقاف تحويل أرباحك في Wassla مؤقتًا لأن Stripe تحتاج إلى معلومات محدّثة."
            )
        elif deadline_text:
            lines.append(
                f"تحتاج Stripe إلى تحديث سريع في حساب استلام أرباحك على Wassla قبل {deadline_text} حتى لا تتوقف التحويلات."
            )
        else:
            lines.append(
                "تحتاج Stripe إلى تحديث سريع في حساب استلام أرباحك على Wassla."
            )
        if rows:
            lines.append("المعلومات المطلوبة:")
            for row in rows:
                suffix = f" ({row['problem_label']})" if row["problem_label"] else ""
                lines.append(f"- {row['label']}{suffix}")
        else:
            lines.append(
                "افتح حساب استلام أرباحك في Wassla للاطلاع على ما هو مطلوب."
            )
        lines.append(
            "للتحديث، افتح Wassla ثم انتقل إلى: الحساب ← كيف تستلم أموالك."
        )
        lines.append(
            "يرجى عدم إرسال الوثائق أو الصور أو أرقام الهوية أو الأرقام البنكية عبر الرسائل أو البريد الإلكتروني. أدخلها داخل التطبيق فقط."
        )
        return lines

    lines = ["Hello,"]
    if paused:
        lines.append(
            "Your Wassla payouts are currently paused because Stripe needs updated information."
        )
    elif deadline_text:
        lines.append(
            f"Stripe needs a quick update on your Wassla payout account by {deadline_text} so your payouts are not paused."
        )
    else:
        lines.append(
            "Stripe needs a quick update on your Wassla payout account."
        )
    if rows:
        lines.append("What is needed:")
        for row in rows:
            suffix = f" ({row['problem_label'].lower()})" if row["problem_label"] else ""
            lines.append(f"- {row['label']}{suffix}")
    else:
        lines.append(
            "Open your payout account in Wassla to see what is needed."
        )
    lines.append(
        "To update it, open Wassla and go to Profile → How you get paid."
    )
    lines.append(
        "Please do not send documents, photos, ID numbers, or bank numbers by message or email. Only enter them inside the app."
    )
    return lines


def traveler_reply_messages(
    account: StripePayoutAccount,
    *,
    preferred_language: str = "en",
    reqs: dict | None = None,
) -> list[dict]:
    """Copy-ready support messages in EN, FR and AR, traveler's language first."""

    current = reqs if reqs is not None else account_requirements(account)
    if not current["items"] and not current["payouts_paused"]:
        return []
    first = (preferred_language or "").lower()
    if first not in {"en", "fr", "ar"}:
        first = "en"
    ordered = sorted(_REPLY_LANGS, key=lambda entry: entry[0] != first)
    messages_out = []
    for lang, label, direction in ordered:
        lines = _reply_lines(
            lang,
            rows=guide_lines(account, lang=lang),
            deadline=current["deadline"],
            paused=current["payouts_paused"],
        )
        messages_out.append(
            {
                "lang": lang,
                "label": label,
                "dir": direction,
                "open": lang == first,
                "lines": lines,
                "text": "\n".join(lines),
            }
        )
    return messages_out


def _country_name(value) -> str:
    code = str(value or "").strip().upper()
    if not (len(code) == 2 and code.isascii() and code.isalpha()):
        return ""
    return FLAGS.get(code, (code,))[0]


def stripe_timeline(account: StripePayoutAccount) -> list[dict]:
    """Plain-language timeline from existing audit rows and notifications."""

    events: list[dict] = []
    if account.setup_completed_at:
        events.append({"at": account.setup_completed_at, "title": "Setup finished", "detail": ""})

    audit_rows = list(
        AdminAuditLog.objects.filter(
            target_type="finance.stripepayoutaccount",
            target_id=str(account.pk),
            action__in=_AUDIT_ACTIONS,
        )
        .select_related("actor")
        .order_by("-created_at", "-id")[:TIMELINE_LIMIT]
    )
    for row in audit_rows:
        after = row.after if isinstance(row.after, dict) else {}
        if row.action == "payout_account.bound":
            country = _country_name(after.get("country"))
            events.append(
                {
                    "at": row.created_at,
                    "title": "Account opened",
                    "detail": f"Opened for {country}" if country else "",
                }
            )
        elif row.action == "payout_account.change_confirmed":
            events.append(
                {"at": row.created_at, "title": "Email code confirmed", "detail": ""}
            )
        elif row.action == "payout_account.bank_changed":
            events.append(
                {"at": row.created_at, "title": "Bank account changed", "detail": ""}
            )
        elif row.action == REMINDER_ACTION:
            who = display_name(row.actor) if row.actor_id else "Staff"
            state_text = "Payouts paused" if after.get("payouts_paused") else "Information needed"
            events.append(
                {
                    "at": row.created_at,
                    "title": "Reminder sent again",
                    "detail": f"{who} · {state_text}",
                }
            )
        elif row.action == "payout_account.retired":
            who = display_name(row.actor) if row.actor_id else "Staff"
            events.append(
                {"at": row.created_at, "title": "Account retired", "detail": who}
            )

    if account.creation_operation_key:
        op_ref = (
            PayoutProviderOperation.objects.filter(
                idempotency_key=account.creation_operation_key
            )
            .values_list("public_reference", flat=True)
            .first()
        )
        if op_ref:
            agreements = (
                AdminAuditLog.objects.filter(
                    target_type="finance.travelerpayoutmethod",
                    action="payout_account.agreement_accepted",
                    after__operation=str(op_ref),
                )
                .order_by("-created_at", "-id")[:5]
            )
            for row in agreements:
                after = row.after if isinstance(row.after, dict) else {}
                country = _country_name(after.get("country"))
                events.append(
                    {
                        "at": row.created_at,
                        "title": "Stripe agreement accepted",
                        "detail": country,
                    }
                )

    notices = list(
        Notification.objects.filter(
            recipient_id=account.traveler_id,
            channel=channels.PAYOUT_STATUS_CHANGED,
            payload__currency="EUR",
            payload__event__in=tuple(_NOTICE_LABELS),
            created_at__gte=account.created_at,
        ).order_by("-created_at", "-pk")[:TIMELINE_LIMIT]
    )
    if notices:
        email_keys = OutboundMessage.objects.filter(
            Q(key__startswith=f"payout_req:{account.public_reference}:")
            | Q(key__startswith=f"payout_bank_changed:{account.public_reference}:"),
            recipient_user_id=account.traveler_id,
            created_at__gte=account.created_at,
        )
        emailed_events = {
            idempotent_event_id(channels.PAYOUT_STATUS_CHANGED, key)
            for key in email_keys.values_list("key", flat=True)
        }
        for notice in notices:
            event_name = (notice.payload or {}).get("event", "")
            title = _NOTICE_LABELS.get(event_name)
            if not title:
                continue
            detail = (
                "In-app, push and email"
                if notice.event_id in emailed_events
                else "In-app and push"
            )
            events.append({"at": notice.created_at, "title": title, "detail": detail})

    events.sort(key=lambda entry: entry["at"], reverse=True)
    return events[:TIMELINE_LIMIT]


def _last_reminder(account: StripePayoutAccount):
    return (
        AdminAuditLog.objects.filter(
            target_type="finance.stripepayoutaccount",
            target_id=str(account.pk),
            action=REMINDER_ACTION,
        )
        .order_by("-created_at", "-id")
        .first()
    )


def reminder_state(account: StripePayoutAccount, *, now=None) -> dict:
    current_time = now or timezone.now()
    last = _last_reminder(account)
    next_at = last.created_at + REMINDER_COOLDOWN if last else None
    blocked = bool(next_at and next_at > current_time)
    return {
        "last_at": last.created_at if last else None,
        "next_at": next_at if blocked else None,
        "can_send": not blocked,
    }


def build_stripe_panel(request, person, caps, *, mode: str) -> dict | None:
    """View model for the Stripe section of a traveler's Payouts tab."""

    from .console_manual_presenter import HOLD_REASONS, _humanize, hold_amount_text
    from .console_views import _finance_can_act

    if not caps("view_finance_summary", "view_payouts"):
        return None
    account = (
        StripePayoutAccount.objects.filter(
            traveler=person, active=True, provider_mode=mode
        )
        .order_by("-created_at")
        .first()
    )
    if account is None:
        return None

    account_holds = list(
        FinanceHold.objects.filter(account=account, cleared_at__isnull=True).order_by(
            "pk"
        )
    )
    verdict = evaluate_readiness(account, holds_exist=bool(account_holds))
    reqs = account_requirements(account, verdict=verdict)
    paused = reqs["payouts_paused"]
    summary = stripe_state_summary(verdict, paused=paused)
    missing = guide_lines(account, lang="en")
    has_missing = bool(reqs["items"] or paused)
    can_prompt = has_missing and summary["code"] != "old_kind"
    may_act = caps("retry_payouts", "view_payouts") and _finance_can_act(
        request, account.provider_mode
    )
    remind = None
    if may_act and can_prompt:
        state = reminder_state(account)
        remind = {
            **state,
            "url": reverse("admin_console:payout-account-remind", args=(account.pk,)),
            "form": PayoutAccountReasonForm() if state["can_send"] else None,
        }
    country_code = account_country(account)
    return {
        "state": summary,
        "account_masked": mask_account(account.provider_account_id),
        "bank": account.eur_bank_present,
        "checked_at": account.readiness_checked_at,
        "country_code": country_code,
        "country": _country_name(country_code),
        "mode": account.provider_mode,
        "has_missing": has_missing,
        "missing": missing,
        "deadline": reqs["deadline"],
        "deadline_passed": bool(reqs["deadline"] and reqs["deadline"] <= timezone.now()),
        "paused": paused,
        "replies": traveler_reply_messages(
            account,
            preferred_language=getattr(person, "preferred_language", "en"),
            reqs=reqs,
        )
        if can_prompt
        else [],
        "timeline": stripe_timeline(account),
        "remind": remind,
        "holds": [
            {
                "reason": HOLD_REASONS.get(
                    hold.reason_code, _humanize(hold.reason_code)
                ),
                "amount": hold_amount_text(hold),
                "opened_at": hold.opened_at,
            }
            for hold in account_holds
        ],
        "retire_url": reverse("admin_console:payout-account-retire", args=(account.pk,))
        if may_act
        else None,
    }


def send_payout_reminder(
    *, actor, account_id: int, reason: str, now=None
) -> AdminAuditLog:
    """Resend the requirements notice once per hour per account with audit."""

    if not has_all_admin_permissions(actor, "retry_payouts", "view_payouts"):
        raise PermissionDenied("You do not have permission to send payout reminders.")
    clean_reason = str(reason or "").strip()
    if not clean_reason:
        raise ValidationError("A reason is required.", code="reason_required")
    if len(clean_reason) > 500:
        raise ValidationError(
            "Enter a reason of up to 500 characters.", code="reason_too_long"
        )
    sent_at = now or timezone.now()
    with transaction.atomic():
        account = (
            StripePayoutAccount.objects.select_for_update(of=("self",), no_key=True)
            .select_related("traveler")
            .get(pk=account_id)
        )
        if not account.active:
            raise ValidationError(
                "This payout account is retired.", code="account_inactive"
            )
        verdict = evaluate_readiness(account, now=sent_at)
        if verdict.reason == "controller_unexpected":
            raise ValidationError(
                "Retire this old kind of account before reminding the traveler.",
                code="old_kind_account",
            )
        reqs = account_requirements(account, verdict=verdict)
        if not reqs["items"] and not reqs["payouts_paused"]:
            raise ValidationError(
                "Nothing is missing on this payout account.", code="nothing_missing"
            )
        previous = _last_reminder(account)
        if previous is not None and previous.created_at > sent_at - REMINDER_COOLDOWN:
            raise ValidationError(
                "A reminder was sent less than an hour ago. Try again later.",
                code="reminder_rate_limited",
            )
        missing_codes = [entry["code"] for entry in reqs["items"]]
        before = {
            "last_reminder_at": previous.created_at.isoformat() if previous else None,
            "payouts_paused": reqs["payouts_paused"],
            "missing_items": missing_codes,
        }
        stage = resend_requirements_notice(account, now=sent_at)
        after = {
            "last_reminder_at": sent_at.isoformat(),
            "stage": stage,
            "payouts_paused": reqs["payouts_paused"],
            "missing_items": missing_codes,
            "mode": account.provider_mode,
        }
        return record_admin_action(
            actor=actor,
            action=REMINDER_ACTION,
            target=account,
            before=before,
            after=after,
            reason=clean_reason,
        )


@require_POST
def payout_account_remind(request, pk: int):
    """`retry_payouts` + `view_payouts`, active finance mode, reason, 1/hour."""

    from .console_views import _require_finance_mode

    account = get_object_or_404(
        StripePayoutAccount.objects.select_related("traveler"), pk=pk
    )
    _require_finance_mode(request, account.provider_mode)
    if not has_all_admin_permissions(request.user, "retry_payouts", "view_payouts"):
        raise PermissionDenied("You do not have permission to send payout reminders.")
    back = _tab_url(account.traveler, "payouts")
    form = PayoutAccountReasonForm(request.POST)
    if not form.is_valid():
        messages.error(request, "Enter a reason of up to 500 characters.")
        return redirect(back)
    try:
        send_payout_reminder(
            actor=request.user,
            account_id=account.pk,
            reason=form.cleaned_data["reason"],
        )
    except ValidationError as exc:
        messages.error(request, " ".join(getattr(exc, "messages", None) or [str(exc)]))
    else:
        messages.success(
            request, "The reminder was sent by push, in-app notice and email."
        )
    return redirect(back)


def payout_account_retire(request, pk: int):
    """`retry_payouts` only; the guard is on the URL, the domain re-checks it."""

    from .console_views import _payout_accounts_page, _require_finance_mode

    account = get_object_or_404(
        StripePayoutAccount.objects.select_related("traveler"), pk=pk
    )
    _require_finance_mode(request, account.provider_mode)
    back = _tab_url(account.traveler, "payouts")
    form = PayoutAccountReasonForm(request.POST or None)
    if request.method == "POST" and form.is_valid():
        try:
            retire_account(
                actor=request.user,
                account_id=account.pk,
                reason=form.cleaned_data["reason"],
            )
        except (ValidationError, PermissionDenied) as exc:
            form.add_error(None, " ".join(getattr(exc, "messages", None) or [str(exc)]))
        else:
            messages.success(
                request,
                "The Stripe payout account is retired. The traveler's next payout setup "
                "opens a new account for the country they declare.",
            )
            return redirect(back)
    name = (account.traveler.full_name or "").split(" ")[0] or "the traveler"
    country = _country_name(account_country(account)) or account_country(account)
    return _payout_accounts_page(
        request,
        ask={
            "title": f"Retire {name}’s Stripe account?",
            "text": (
                f"Account {mask_account(account.provider_account_id)}, opened for "
                f"{country} in {account.provider_mode} mode. "
                "Stripe cannot change the country of an account."
            ),
            "preview": "admin/console/_retire_effects.html",
            "form": form,
            "submit": "Retire account",
            "danger": True,
            "cancel_url": back,
        },
    )


def _may_approve(actor, payout):
    return actor.pk not in (payout.traveler_id, payout.deal.sender_id) and has_all_admin_permissions(
        actor, "review_payout_profiles", "view_payout_sensitive"
    )


def destination_review(actor, payout):
    if not _may_approve(actor, payout):
        return None
    change = review_change(payout)
    return {**change, "form": PayoutAccountReasonForm()} if change else None


@require_POST
def approve_destination(request, pk: int, confirmation_reference):
    from .console_views import _require_finance_mode

    payout = get_object_or_404(Payout.objects.select_related("deal"), pk=pk)
    _require_finance_mode(request, payout.provider_mode)
    if not _may_approve(request.user, payout):
        raise PermissionDenied("Independent payout review is required.")
    form = PayoutAccountReasonForm(request.POST)
    if form.is_valid():
        try:
            approve_change(
                actor=request.user,
                payout_id=payout.pk,
                confirmation_reference=confirmation_reference,
                reason=form.cleaned_data["reason"],
            )
        except ValidationError:
            messages.error(
                request, "The payout or account changed. Review the current details."
            )
        else:
            messages.success(
                request, "Destination approved. The usual payout checks still apply."
            )
    else:
        messages.error(request, "Enter a reason of up to 500 characters.")
    return redirect("admin_console:payout-detail", pk=payout.pk)
