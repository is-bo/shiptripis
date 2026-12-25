"""The page a payment provider sends the payer's browser back to (J7D).

Stripe and Chargily both finish a hosted checkout by sending the browser to
`/pay/<reference>/return?result=success|failure`. Until J7D that page said the
same thing whatever happened, because the redirect is not evidence. It still is
not: **the query string never decides what this page says.** What changed is
that the page now reads the one thing that is evidence -- the order's own state,
moved only by a signature-verified webhook -- and says what that state is:

* paid, by the payment that just returned        -> *Payment complete*
* paid, by another payment                       -> *already completed*
* the returning payment is still being confirmed -> *We're confirming...*,
  re-checked a few times on a backing-off schedule, then an honest
  "taking longer than usual" with a manual *Check again*
* the provider reported a failure                -> *Payment wasn't completed*
* cancelled / expired / abandoned at the provider -> *Payment cancelled*
* order closed, or no such reference             -> *This link is no longer active*

`result` is used for one thing only: telling "the payer came back through the
failure door with nothing settled" (cancelled, not completed) from "the payer
came back through the success door and the webhook has not landed yet"
(pending). Neither branch ever claims money moved. A forged `result=success` on
an unpaid order renders the pending state, then the slow state -- never success.

**What the page discloses.** The amount, in the money the card was charged in
(a guest's only to the browser that comes back from paying, `guest_return_proof`),
the purpose in generic words, the outcome, and to the Sender that their parcel
is posted -- the same class of facts the guest page shows to its token holder.
Never a party, an email, an address, a route, a parcel, a deal or an order id.
The reference is a random UUID the payer's own browser was sent to; the page is
throttled like the guest page and asks search engines and referrers to keep
away.

**Who is reading.** The newest attempt says whether the payer came from a
guest link. A guest has no Wassla app and is never told to open one; the
Sender, who left the app for the provider, gets a button back to it and is told
the app updates by itself.
"""

from __future__ import annotations

from urllib.parse import quote

from django.http import HttpRequest, HttpResponse
from django.shortcuts import render
from django.utils.crypto import constant_time_compare
from django.views.decorators.http import require_GET

from apps.parcels.models import DeliveryRequest

from .guest_web import COPY as GUEST_COPY
from .guest_web import LANGUAGE_NAMES, LANGUAGES, _amount, _language, _throttled
from .local_currency import charged_fields, format_local
from .models import (
    HELD_PAYMENT,
    PaymentAttempt,
    PaymentOrder,
    PaymentProvider,
    PaymentRefund,
)
from .services import guest_receipt_email_required, guest_return_proof

#: Backing-off re-check delays, in seconds, for a return still being confirmed.
#: Six re-reads over ~46 s: long enough for a webhook that is merely slow, short
#: enough that a page left open does not poll forever. After the last one the
#: page stops and offers a manual check.
RECHECK_DELAYS = (3, 3, 5, 5, 10, 20)

RETURN_COPY: dict[str, dict[str, str]] = {
    "en": {
        "title": "Wassla — payment",
        "languages": "Language",
        "amount_paid": "You paid",
        "amount_pending": "Amount being confirmed",
        "amount_due": "Amount still due",
        "success_title": "Payment complete",
        "posted_line": "Your parcel is posted. Travelers can see it now.",
        "checking_line": "We check your parcel first, then travelers can see it.",
        "close_guest": "Thank you. You can close this page.",
        "held_app": "Your money is safe",
        "held_guest": "Wassla holds the money",
        "held_body": "The traveler is paid 48 hours after delivery",
        "back_to_app": "Back to Wassla",
        "back_caption": "Or close this page. The app updates by itself.",
        "receipt_sent": "Receipt sent",
        "receipt_queued": "Your receipt is on its way",
        "receipt_where": "Check your email",
        "charged_dzd": "Charged in dinars: {amount}",
        "refund_title": "If you get a full refund",
        "refund_body": "You get {amount} back",
        "paid_title": "This is already paid",
        "paid_body": "Nothing more to do.",
        "unapplied_refund": (
            "Your payment wasn't needed, so it is being refunded to you in full."
        ),
        "pending_title": "We're confirming your payment",
        "pending_body": (
            "This usually takes a moment. This page checks again by itself."
        ),
        "slow_title": "Still confirming your payment",
        "slow_body": (
            "This is taking longer than usual. You don't need to pay again — "
            "if the payment went through, it will show here."
        ),
        "check_again": "Check again",
        "failed_title": "Payment wasn't completed",
        "failed_body": "The payment didn't go through, so nothing was charged.",
        "not_completed_body": "No completed payment was recorded.",
        "cancelled_title": "Payment cancelled",
        "cancelled_body": "No completed payment was recorded.",
        "retry_guest": "To try again, open the payment link you were sent.",
        "inactive_title": "This link is no longer active",
        "inactive_body": (
            "No payment can be made from this page. If a payment is still "
            "needed, start again from where you were asked to pay."
        ),
    },
    "fr": {
        "title": "Wassla — paiement",
        "languages": "Langue",
        "amount_paid": "Vous avez payé",
        "amount_pending": "Montant en cours de vérification",
        "amount_due": "Montant restant dû",
        "success_title": "Paiement effectué",
        "posted_line": "Votre colis est publié. Les voyageurs peuvent le voir.",
        "checking_line": (
            "Nous vérifions d’abord votre colis, puis les voyageurs pourront le "
            "voir."
        ),
        "close_guest": "Merci. Vous pouvez fermer cette page.",
        "held_app": "Votre argent est en sécurité",
        "held_guest": "Wassla garde l’argent",
        "held_body": "Le voyageur est payé 48 heures après la livraison",
        "back_to_app": "Revenir à Wassla",
        "back_caption": (
            "Ou fermez cette page. L’application se met à jour toute seule."
        ),
        "receipt_sent": "Reçu envoyé",
        "receipt_queued": "Votre reçu arrive",
        "receipt_where": "Consultez votre boîte e-mail",
        "charged_dzd": "Débité en dinars : {amount}",
        "refund_title": "En cas de remboursement intégral",
        "refund_body": "Vous récupérez {amount}",
        "paid_title": "C’est déjà payé",
        "paid_body": "Vous n’avez plus rien à faire.",
        "unapplied_refund": (
            "Votre paiement n’était plus nécessaire : il vous est remboursé "
            "intégralement."
        ),
        "pending_title": "Nous vérifions votre paiement",
        "pending_body": (
            "Cela ne prend généralement qu’un instant. Cette page se met à "
            "jour toute seule."
        ),
        "slow_title": "Vérification toujours en cours",
        "slow_body": (
            "C’est plus long que d’habitude. Inutile de payer une seconde "
            "fois : si le paiement est passé, il s’affichera ici."
        ),
        "check_again": "Vérifier à nouveau",
        "failed_title": "Le paiement n’a pas abouti",
        "failed_body": "Le paiement a échoué : rien n’a été débité.",
        "not_completed_body": "Aucun paiement n’a été enregistré.",
        "cancelled_title": "Paiement annulé",
        "cancelled_body": "Aucun paiement n’a été enregistré.",
        "retry_guest": (
            "Pour réessayer, ouvrez le lien de paiement qui vous a été envoyé."
        ),
        "inactive_title": "Ce lien n’est plus actif",
        "inactive_body": (
            "Aucun paiement ne peut être effectué depuis cette page. Si un "
            "paiement est encore nécessaire, recommencez depuis l’endroit où "
            "il vous a été demandé."
        ),
    },
    "ar": {
        "title": "Wassla — الدفع",
        "languages": "اللغة",
        "amount_paid": "المبلغ المدفوع",
        "amount_pending": "المبلغ قيد التأكيد",
        "amount_due": "المبلغ المتبقّي",
        "success_title": "تمّ الدفع",
        "posted_line": "نُشر طردك. يمكن للمسافرين رؤيته الآن.",
        "checking_line": "نتحقّق من طردك أولًا، ثم يراه المسافرون.",
        "close_guest": "شكرًا لك. يمكنك إغلاق هذه الصفحة.",
        "held_app": "أموالك في أمان",
        "held_guest": "تحتفظ Wassla بالمبلغ",
        "held_body": "يُدفع للمسافر بعد 48 ساعة من التسليم",
        "back_to_app": "العودة إلى Wassla",
        "back_caption": "أو أغلق هذه الصفحة. يتحدّث التطبيق تلقائيًا.",
        "receipt_sent": "أُرسل الإيصال",
        "receipt_queued": "الإيصال في طريقه إليك",
        "receipt_where": "تحقّق من بريدك الإلكتروني",
        "charged_dzd": "المبلغ المقتطع بالدينار: {amount}",
        "refund_title": "عند الاسترداد الكامل",
        "refund_body": "يعود إليك {amount}",
        "paid_title": "تم الدفع بالفعل",
        "paid_body": "لا حاجة إلى أي إجراء آخر.",
        "unapplied_refund": (
            "لم يعد الدفع مطلوبًا. سيُردّ إليك المبلغ كاملًا."
        ),
        "pending_title": "نتحقّق من دفعك",
        "pending_body": "يستغرق ذلك عادةً لحظات. تُحدَّث هذه الصفحة تلقائيًا.",
        "slow_title": "ما زلنا نتحقّق من دفعك",
        "slow_body": (
            "يستغرق الأمر وقتًا أطول من المعتاد. لا داعي للدفع مرة أخرى؛ إن "
            "تمّ الدفع فسيظهر هنا."
        ),
        "check_again": "تحقّق مجددًا",
        "failed_title": "لم يكتمل الدفع",
        "failed_body": "لم ينجح الدفع، ولم يُقتطع أي مبلغ.",
        "not_completed_body": "لم يُسجَّل أي دفع مكتمل.",
        "cancelled_title": "أُلغي الدفع",
        "cancelled_body": "لم يُسجَّل أي دفع مكتمل.",
        "retry_guest": "لإعادة المحاولة، افتح رابط الدفع الذي أُرسل إليك.",
        "inactive_title": "لم يعد هذا الرابط صالحًا",
        "inactive_body": (
            "لا يمكن الدفع من هذه الصفحة. إن كان الدفع لا يزال مطلوبًا، "
            "فابدأ من جديد من حيث طُلب منك الدفع."
        ),
    },
}

#: The heading and the first line of each state.
_HEADING = {
    "success": "success_title",
    "already_paid": "paid_title",
    "pending": "pending_title",
    "slow": "slow_title",
    "failed": "failed_title",
    "not_completed": "failed_title",
    "cancelled": "cancelled_title",
    "inactive": "inactive_title",
}
_BODY = {
    "already_paid": "paid_body",
    "pending": "pending_body",
    "slow": "slow_body",
    "failed": "failed_body",
    "not_completed": "not_completed_body",
    "cancelled": "cancelled_body",
    "inactive": "inactive_body",
}

#: Opens the installed app (AndroidManifest.xml, Info.plist). It names no
#: screen: the app comes back where the sender left it.
APP_LINK = "wassla://"

_SETTLED = (PaymentOrder.Status.PAID,)
_DEAD_ATTEMPT = (
    PaymentAttempt.Status.CANCELLED,
    PaymentAttempt.Status.EXPIRED,
)
_IN_FLIGHT = (
    PaymentAttempt.Status.CREATED,
    PaymentAttempt.Status.CHECKOUT_PENDING,
    PaymentAttempt.Status.PROCESSING,
)


def _dinars(amount_minor: int, exponent: int, lang: str) -> str:
    """`6,375 DA` / `6 375 DA` -- the app's own dinar rendering."""

    units = int(amount_minor) // (10**exponent) if exponent else int(amount_minor)
    grouped = f"{units:,}"
    if lang != "en":
        grouped = grouped.replace(",", " ")
    return f"{grouped} DA"


def _receipt_line(attempt: PaymentAttempt, t: dict) -> str:
    """Only when Wassla really is sending this payer a receipt.

    Email must be switched on, the payer must have given an address, and the
    outbox must hold a live (pending or dispatched) receipt for this very
    payment. A cancelled or failed message gets no sentence at all.
    """

    if not guest_receipt_email_required() or not attempt.guest_email:
        return ""
    from apps.notifications.models import OutboundMessage

    status = (
        OutboundMessage.objects.filter(
            key=f"guest_payment:attempt:{attempt.pk}:succeeded"
        )
        .values_list("status", flat=True)
        .first()
    )
    if status == OutboundMessage.Status.DISPATCHED:
        return t["receipt_sent"]
    if status == OutboundMessage.Status.PENDING:
        return t["receipt_queued"]
    return ""


def _posted_line(order: PaymentOrder, t: dict) -> str:
    """What the posting payment did, read from the request it published."""

    if order.purpose != PaymentOrder.Purpose.POSTING_DEPOSIT:
        return ""
    return {
        DeliveryRequest.Status.OPEN: t["posted_line"],
        DeliveryRequest.Status.PENDING_APPROVAL: t["checking_line"],
    }.get(order.delivery_request.status, "")


def _state(order: PaymentOrder | None, latest, result: str) -> str:
    """The page's one answer, from the server's state alone."""

    if order is None:
        return "inactive"
    if order.status in _SETTLED:
        if (
            latest is not None
            and latest.status == PaymentAttempt.Status.SUCCEEDED
            and not latest.is_unapplied
            and result != "failure"
        ):
            return "success"
        return "already_paid"
    if not order.is_collectable:
        return "inactive"
    if latest is None:
        return "not_completed" if result == "failure" else "inactive"
    if latest.status == PaymentAttempt.Status.SUCCEEDED and not latest.is_unapplied:
        # Applied to an order that is still collectable: this payment went
        # through and something else is still owed on the obligation.
        return "success"
    if latest.status == PaymentAttempt.Status.FAILED:
        # A held payment is being checked, never "nothing was charged": the
        # page says not to pay again (G1).
        held = PaymentAttempt.objects.filter(HELD_PAYMENT, pk=latest.pk).exists()
        return "slow" if held else "failed"
    if latest.status in _DEAD_ATTEMPT:
        return "cancelled"
    if latest.status in _IN_FLIGHT:
        if result == "failure":
            # Stripe only uses the failure door for "I left the checkout";
            # Chargily uses it for a declined or abandoned payment and has not
            # said which yet. Neither is a failure we can vouch for.
            return (
                "cancelled"
                if latest.provider == PaymentProvider.STRIPE
                else "not_completed"
            )
        return "pending"
    return "not_completed"


@require_GET
def payment_return_page(request: HttpRequest, reference) -> HttpResponse:
    result = request.GET.get("result", "")
    result = result if result in ("success", "failure") else ""
    try:
        check = int(request.GET.get("check", "0"))
    except ValueError:
        check = 0
    check = max(0, min(check, len(RECHECK_DELAYS)))
    payer = request.GET.get("payer", "")

    if _throttled(request):
        # Answer, but do not re-check: a throttled page is told it is slow,
        # never that the payment failed or that the link is dead.
        return _render(request, _language(request), "slow", status=429, result=result)

    order = (
        PaymentOrder.objects.select_related("owner", "delivery_request")
        .filter(public_reference=reference)
        .first()
    )
    latest = None
    if order is not None:
        latest = (
            PaymentAttempt.objects.select_related("guest_link")
            .filter(order=order)
            .order_by("-created_at", "-pk")
            .first()
        )
    is_guest = latest is not None and latest.guest_link_id is not None

    class _LanguageHint:
        communication_language = (
            latest.guest_link.communication_language
            if is_guest
            else getattr(getattr(order, "owner", None), "preferred_language", "")
        )

    lang = _language(request, _LanguageHint)
    state = _state(order, latest, result)
    if state == "pending" and check >= len(RECHECK_DELAYS):
        state = "slow"

    t = RETURN_COPY[lang]
    lines: list[str] = []
    context: dict = {"is_guest": is_guest, "more_lines": lines}
    if state == "success":
        posted = "" if is_guest else _posted_line(order, t)
        if is_guest:
            lines.append(t["close_guest"])
        elif posted:
            lines.append(posted)
        else:
            context["purpose"] = GUEST_COPY[lang].get(
                f"purpose_{order.purpose}", GUEST_COPY[lang]["purpose_other"]
            )
        context["amount_display"] = _amount(latest.amount_eur_cents, lang)
        context["amount_label"] = t["amount_paid"]
        charged = charged_fields(latest)
        if charged and (
            not is_guest or constant_time_compare(payer, guest_return_proof(latest))
        ):
            exact = format_local(
                charged["charged_minor"], charged["charged_currency"], lang
            )
            context["charged_display"] = exact
            context["refund_line"] = t["refund_body"].format(
                amount=f"\u2066{exact}\u2069"
            )
        if latest.payment_currency == "DZD" and latest.provider_amount_minor:
            context["charged_line"] = t["charged_dzd"].format(
                amount=_dinars(
                    latest.provider_amount_minor,
                    latest.provider_amount_exponent or 0,
                    lang,
                )
            )
        if is_guest:
            context["receipt"] = _receipt_line(latest, t)
    elif state == "already_paid":
        if is_guest:
            lines.append(t["close_guest"])
        if (
            latest is not None
            and latest.status == PaymentAttempt.Status.SUCCEEDED
            and latest.is_unapplied
            and PaymentRefund.objects.filter(
                attempt=latest, reason=PaymentRefund.Reason.UNAPPLIED_PAYMENT
            ).exists()
        ):
            lines.append(t["unapplied_refund"])
    elif state in ("pending", "slow"):
        context["amount_display"] = _amount(latest.amount_eur_cents, lang)
        context["amount_label"] = t["amount_pending"]
        if state == "pending":
            context["recheck_after"] = RECHECK_DELAYS[check]
            context["recheck_href"] = _href(lang, "success", check + 1, payer=payer)
        # A manual check re-reads once and does not restart the automatic
        # schedule: the reader asked for one look, not another minute of it.
        context["check_href"] = _href(
            lang, "success", len(RECHECK_DELAYS), payer=payer
        )
    elif state in ("failed", "cancelled", "not_completed"):
        if order.outstanding_eur_cents > 0:
            context["amount_display"] = _amount(order.outstanding_eur_cents, lang)
            context["amount_label"] = t["amount_due"]
        if is_guest:
            lines.append(t["retry_guest"])
    if state != "inactive" and not is_guest:
        context["app_link"] = APP_LINK

    return _render(
        request,
        lang,
        state,
        status=404 if state == "inactive" else 200,
        result=result,
        extra=context,
    )


def _href(lang: str, result: str, check: int | None = None, *, payer: str = "") -> str:
    query = f"?result={result}&lang={lang}" if result else f"?lang={lang}"
    if check:
        query += f"&check={check}"
    if payer:
        query += f"&payer={quote(payer, safe='')}"
    return query


def _render(
    request: HttpRequest,
    lang: str,
    state: str,
    *,
    status: int,
    result: str,
    extra: dict | None = None,
) -> HttpResponse:
    t = RETURN_COPY[lang]
    context = {
        "lang": lang,
        "dir": "rtl" if lang == "ar" else "ltr",
        "t": t,
        "state": state,
        "heading": t[_HEADING[state]],
        "body": t[_BODY[state]] if state in _BODY else "",
        "languages": [
            {
                "code": code,
                "name": LANGUAGE_NAMES[code],
                "current": code == lang,
                "href": _href(code, result, payer=request.GET.get("payer", "")),
            }
            for code in LANGUAGES
        ],
        **(extra or {}),
    }
    if state == "slow" and "check_href" not in context:
        context["check_href"] = _href(lang, "success", len(RECHECK_DELAYS))
    return render(request, "payments/return.html", context, status=status)
