"""Texts for Wassla's card payment page (`templates/payments/card.html`)."""

from __future__ import annotations

CARD_COPY: dict[str, dict[str, str]] = {
    "en": {
        "title": "Wassla — payment",
        "languages": "Language",
        "you_pay": "You pay",
        "or_card": "or pay by card",
        "pay": "Pay {amount}",
        "paying": "Paying…",
        "keep_open": "Please keep this page open.",
        "safe": "Secure payment. Wassla never sees your card.",
        "refused_title": "Your bank refused this card",
        "refused_body": "Nothing was charged. Try another card.",
        "failed_title": "Something went wrong",
        "failed_body": (
            "Tap Try again to see where your payment stands. You won't pay twice."
        ),
        "try_again": "Try again",
        "loading": "Loading the card page",
        "receipt_title": "Receipt by email",
        "unavailable_title": "The card page isn't available right now",
        "unavailable_body": "Try again in a moment. You won't pay twice.",
        "check_again": "Check again",
        "inactive_title": "This link is no longer active",
        "inactive_body": (
            "No payment can be made from this page. If a payment is still "
            "needed, start again from where you were asked to pay."
        ),
        "noscript": "Turn on JavaScript in your browser to pay by card.",
    },
    "fr": {
        "title": "Wassla — paiement",
        "languages": "Langue",
        "you_pay": "Vous payez",
        "or_card": "ou payer par carte",
        "pay": "Payer {amount}",
        "paying": "Paiement en cours…",
        "keep_open": "Gardez cette page ouverte.",
        "safe": "Paiement sécurisé. Wassla ne voit jamais votre carte.",
        "refused_title": "Votre banque a refusé cette carte",
        "refused_body": "Rien n’a été débité. Essayez une autre carte.",
        "failed_title": "Un problème est survenu",
        "failed_body": (
            "Touchez Réessayer pour voir où en est votre paiement. Vous ne "
            "paierez pas deux fois."
        ),
        "try_again": "Réessayer",
        "loading": "Chargement de la page de carte",
        "receipt_title": "Reçu par e-mail",
        "unavailable_title": "La page de carte n’est pas disponible pour le moment",
        "unavailable_body": "Réessayez dans un instant. Vous ne paierez pas deux fois.",
        "check_again": "Vérifier à nouveau",
        "inactive_title": "Ce lien n’est plus actif",
        "inactive_body": (
            "Aucun paiement ne peut être effectué depuis cette page. Si un "
            "paiement est encore nécessaire, recommencez depuis l’endroit où "
            "il vous a été demandé."
        ),
        "noscript": "Activez JavaScript dans votre navigateur pour payer par carte.",
    },
    "ar": {
        "title": "Wassla — الدفع",
        "languages": "اللغة",
        "you_pay": "المبلغ المطلوب",
        "or_card": "أو ادفع بالبطاقة",
        "pay": "ادفع {amount}",
        "paying": "جارٍ الدفع…",
        "keep_open": "يُرجى إبقاء هذه الصفحة مفتوحة.",
        "safe": "دفع آمن. لا ترى Wassla بطاقتك أبدًا.",
        "refused_title": "رفض مصرفك هذه البطاقة",
        "refused_body": "لم يُقتطع أي مبلغ. جرّب بطاقة أخرى.",
        "failed_title": "حدث خطأ ما",
        "failed_body": "اضغط «أعد المحاولة» لمعرفة حالة دفعتك. لن تدفع مرتين.",
        "try_again": "أعد المحاولة",
        "loading": "جارٍ تحميل صفحة البطاقة",
        "receipt_title": "الإيصال عبر البريد الإلكتروني",
        "unavailable_title": "صفحة البطاقة غير متاحة حاليًا",
        "unavailable_body": "أعد المحاولة بعد لحظة. لن تدفع مرتين.",
        "check_again": "تحقّق مجددًا",
        "inactive_title": "لم يعد هذا الرابط صالحًا",
        "inactive_body": (
            "لا يمكن الدفع من هذه الصفحة. إن كان الدفع لا يزال مطلوبًا، "
            "فابدأ من جديد من حيث طُلب منك الدفع."
        ),
        "noscript": "فعّل JavaScript في متصفحك للدفع بالبطاقة.",
    },
}
