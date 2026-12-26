"""What a notification says, in the reader's language.

The one home of notification text: the phone notification (`push`) and the
bell list (`serializers`) both read it, so they always say the same thing.
A notice has three parts:

- ``title``: what happened, and who did it, by first name only (spec 4.2);
- ``about``: which parcel or trip, as "title · city → city";
- ``next_step``: what the person can do now. Empty when there is nothing.

The text is written when it is read, from the ids in the payload: a stored
notice keeps no name, title or city, so an erased account leaves none behind.
A person's name, a parcel or a trip is read only when the reader is a party to
it, or while it is publicly listed.

Never in any part: a code, an address, an amount, a chat message's words, an
identity or payout detail, or a tracking number. With ``lock_screen`` (the
phone notification) the parcel's title is also left out when it is medicine or
needs staff approval, and when the reader is not a party to it: the title is
its sender's free text and strangers' phones do not show it.
"""

from __future__ import annotations

import unicodedata
from collections import defaultdict
from dataclasses import dataclass, field
from typing import Any, NamedTuple

from django.utils import translation

from apps.core import channels
from apps.locations.city_names import city_name
from apps.locations.models import attach_places

_TITLE_MAX = 60


class Notice(NamedTuple):
    title: str
    about: str
    next_step: str

    @property
    def body(self) -> str:
        """The text under the title of a phone notification."""

        return "\n".join(part for part in (self.about, self.next_step) if part)


@dataclass(frozen=True)
class Event:
    """One notice to word: who reads it, about which event, in which language."""

    reader_id: int
    channel: str
    payload: dict[str, Any]
    language: str
    ids: dict[str, int] = field(init=False)

    def __post_init__(self) -> None:
        # Old payloads are untyped: anything that is not a positive id is absent.
        ids = {}
        for name in ("deal_id", "match_id", "parcel_id", "request_id", "journey_id", "leg_id"):
            text = str(self.payload.get(name) or "")
            if text.isascii() and text.isdigit() and 0 < len(text) < 19:
                ids[name] = int(text)
        if "parcel_id" in ids:
            ids["request_id"] = ids["parcel_id"]
        object.__setattr__(self, "ids", ids)


# --- the copy ----------------------------------------------------------------

#: Who acted, when no name may be shown. No sentence agrees in gender with
#: `{who}`: an Arabic verb would, so the Arabic texts put a noun before the name.
_SOMEBODY = {
    "traveler": {"en": "The traveler", "fr": "Le voyageur", "ar": "المسافر"},
    "sender": {"en": "The sender", "fr": "L’expéditeur", "ar": "المُرسِل"},
}

_ROUTE = {"en": "{start} → {end}", "fr": "{start} → {end}", "ar": "من {start} إلى {end}"}

_SEE_REQUEST = {
    "en": "See your request.",
    "fr": "Voir votre demande.",
    "ar": "اطّلع على طلبك.",
}
_CHOOSE_ANOTHER = {
    "en": "Choose another traveler for your parcel.",
    "fr": "Choisissez un autre voyageur pour votre colis.",
    "ar": "اختر مسافرًا آخر لطردك.",
}
_NOTHING_TO_DO = {
    "en": "You have nothing to do.",
    "fr": "Vous n’avez rien à faire.",
    "ar": "لا يلزمك فعل أي شيء.",
}
_SEE_DECISION = {
    "en": "See the decision and what to do next.",
    "fr": "Voir la décision et la prochaine étape.",
    "ar": "اطّلع على القرار والخطوة التالية.",
}
_FOLLOW = {
    "en": "Follow the delivery in Wassla.",
    "fr": "Suivez la livraison dans Wassla.",
    "ar": "تابع التوصيل في Wassla.",
}
_TICKET_OK = {
    "en": "Your trip is verified for this flight.",
    "fr": "Votre trajet est vérifié pour ce vol.",
    "ar": "تم توثيق رحلتك لهذه الطائرة.",
}
_FERRY_OK = {
    "en": "Your trip is verified for this crossing.",
    "fr": "Votre trajet est vérifié pour cette traversée.",
    "ar": "تم توثيق رحلتك لهذا العبور.",
}
_UPLOAD_AGAIN = {
    "en": "See why and upload it again.",
    "fr": "Voir pourquoi et la renvoyer.",
    "ar": "اطّلع على السبب وأعد الرفع.",
}
_UPLOAD_TICKET_AGAIN = {**_UPLOAD_AGAIN, "fr": "Voir pourquoi et le renvoyer."}
_CONFIRM_STEP = {
    "en": "Confirm it so senders can follow their parcel. Running late? Tell them the new time.",
    "fr": "Confirmez pour que les expéditeurs suivent leur colis. En retard ? Indiquez la nouvelle heure.",
    "ar": "أكّد ذلك ليتمكن المُرسِلون من متابعة طرودهم. تأخرت؟ أخبرهم بالموعد الجديد.",
}
_SEE_PAYOUT = {
    "en": "See your payout.",
    "fr": "Voir votre versement.",
    "ar": "اطّلع على تحويل أرباحك.",
}
_NONE = {"en": "", "fr": "", "ar": ""}


def _say(en: str, fr: str, ar: str, next_step: dict[str, str] = _NONE) -> dict:
    return {
        "en": (en, next_step["en"]),
        "fr": (fr, next_step["fr"]),
        "ar": (ar, next_step["ar"]),
    }


def _then(en: str, fr: str, ar: str) -> dict[str, str]:
    return {"en": en, "fr": fr, "ar": ar}


_TRIP_LIVE_NEXT = _then(
    "Everything is approved. Senders on this route can now ask you to carry a parcel.",
    "Tout est approuvé. Les expéditeurs sur ce trajet peuvent vous demander de transporter un colis.",
    "تمت الموافقة على كل شيء. يمكن للمُرسِلين على هذا المسار أن يطلبوا منك نقل طرد.",
)
_TRIP_LIVE = _say(
    "Your trip to {city} is live",
    "Votre trajet vers {city} est en ligne",
    "رحلتك إلى {city} منشورة الآن",
    _TRIP_LIVE_NEXT,
)
#: The same news when the catalogue names no city for the arrival.
_TRIP_LIVE_NO_CITY = _say(
    "Your trip is live", "Votre trajet est en ligne", "رحلتك منشورة الآن", _TRIP_LIVE_NEXT
)

#: Notice key -> language -> (title, next step). A key is a channel, or a
#: channel and the variant `_variant` picks from the payload and the reader.
_COPY: dict[str, dict[str, tuple[str, str]]] = {
    "": _say("Wassla update", "Nouvelle de Wassla", "جديد من Wassla"),
    # the sender's request
    "parcel.created": _say(
        "Your parcel is now visible to travelers",
        "Votre colis est maintenant visible par les voyageurs",
        "طردك ظاهر الآن للمسافرين",
        _then("Find a traveler for it.", "Trouvez un voyageur.", "ابحث عن مسافر لنقله."),
    ),
    "parcel.cancelled": _say(
        "Your request was cancelled",
        "Votre demande a été annulée",
        "تم إلغاء طلبك",
        _then(
            "Travelers can no longer see it.",
            "Les voyageurs ne la voient plus.",
            "لم يعد المسافرون يرونه.",
        ),
    ),
    "parcel.cancelled:rejected": _say(
        "Your request was not approved",
        "Votre demande n’a pas été approuvée",
        "لم تتم الموافقة على طلبك",
        _then(
            "A full refund has been started.",
            "Un remboursement complet a été lancé.",
            "بدأ استرداد المبلغ كاملًا.",
        ),
    ),
    "parcel.deadline_passed": _say(
        "No traveler took your parcel in time",
        "Aucun voyageur n’a pris votre colis à temps",
        "لم يأخذ أي مسافر طردك في الوقت المحدد",
        _then(
            "Extend the deadline or get a full refund.",
            "Prolongez le délai ou soyez remboursé en totalité.",
            "مدّد الموعد أو استردّ المبلغ كاملًا.",
        ),
    ),
    # the request sent to one traveler
    "offer.created": _say(
        "{who} asks you to carry a parcel",
        "{who} vous demande de transporter un colis",
        "طلب من {who} لنقل طرد",
        _then("Accept or decline.", "Acceptez ou refusez.", "اقبل أو ارفض."),
    ),
    "offer.response_reminder": _say(
        "{who} is waiting for your answer",
        "{who} attend votre réponse",
        "{who} بانتظار ردّك",
        _then(
            "Accept or decline before the request expires.",
            "Acceptez ou refusez avant que la demande n’expire.",
            "اقبل أو ارفض قبل انتهاء مهلة الطلب.",
        ),
    ),
    "offer.accepted": _say(
        "{who} accepted your parcel",
        "{who} a accepté votre colis",
        "موافقة من {who} على نقل طردك",
        _then("Prepare the pickup.", "Préparez la remise.", "حضّر لتسليم الطرد."),
    ),
    "offer.updated": _say(
        "A request was closed",
        "Une demande a été fermée",
        "أُغلق أحد الطلبات",
        _then("See what changed.", "Voir ce qui a changé.", "اطّلع على ما تغيّر."),
    ),
    "offer.updated:expired_sender": _say(
        "{who} did not answer in time",
        "{who} n’a pas répondu à temps",
        "لم يصل ردّ من {who} في الوقت المحدد",
        _CHOOSE_ANOTHER,
    ),
    "offer.updated:expired_traveler": _say(
        "A request to you has expired",
        "Une demande que vous aviez reçue a expiré",
        "انتهت مهلة طلب وصلك",
        _then(
            "{who} was waiting for your answer.",
            "{who} attendait votre réponse.",
            "كان الطلب من {who}.",
        ),
    ),
    "offer.updated:declined": _say(
        "{who} cannot carry your parcel",
        "{who} ne peut pas transporter votre colis",
        "اعتذار من {who} عن نقل طردك",
        _CHOOSE_ANOTHER,
    ),
    "offer.updated:closed_sender": _say(
        "{who} ended your request",
        "{who} a mis fin à votre demande",
        "تم إنهاء طلبك من قِبل {who}",
        _CHOOSE_ANOTHER,
    ),
    "offer.updated:closed_traveler": _say(
        "{who} took back the request",
        "{who} a retiré sa demande",
        "تم سحب الطلب من قِبل {who}",
        _NOTHING_TO_DO,
    ),
    "offer.updated:taken_traveler": _say(
        "Another traveler is taking this parcel",
        "Un autre voyageur prend ce colis",
        "سيأخذ مسافر آخر هذا الطرد",
        _NOTHING_TO_DO,
    ),
    "offer.updated:parcel_cancelled_traveler": _say(
        "{who} cancelled the parcel",
        "{who} a annulé son colis",
        "تم إلغاء الطرد من قِبل {who}",
        _NOTHING_TO_DO,
    ),
    "offer.updated:parcel_changed_traveler": _say(
        "{who} changed the parcel",
        "{who} a modifié son colis",
        "تم تغيير تفاصيل الطرد من قِبل {who}",
        _then(
            "The request you received is closed. You may get a new one.",
            "La demande reçue est fermée. Vous pourrez en recevoir une nouvelle.",
            "أُغلق الطلب الذي وصلك. قد يصلك طلب جديد.",
        ),
    ),
    "offer.updated:trip_cancelled_sender": _say(
        "{who} cancelled the trip",
        "{who} a annulé son trajet",
        "تم إلغاء الرحلة من قِبل {who}",
        _CHOOSE_ANOTHER,
    ),
    "offer.updated:offer_total_changed": _say(
        "{who} lowered the Boost",
        "{who} a réduit le Boost",
        "تم خفض قيمة التعزيز من قِبل {who}",
        _then(
            "Check the new total before you answer.",
            "Vérifiez le nouveau total avant de répondre.",
            "راجع المجموع الجديد قبل الرد.",
        ),
    ),
    "offer.economics_changed:sender": _say(
        "{who} saw the new total",
        "{who} a vu le nouveau total",
        "تم الاطلاع على المجموع الجديد من قِبل {who}",
        _SEE_REQUEST,
    ),
    "offer.economics_changed:traveler": _say(
        "{who} changed the Boost",
        "{who} a modifié le Boost",
        "تم تغيير قيمة التعزيز من قِبل {who}",
        _then("See the new total.", "Voir le nouveau total.", "اطّلع على المجموع الجديد."),
    ),
    # money
    "payment.captured": _say(
        "Payment confirmed",
        "Paiement confirmé",
        "تم تأكيد الدفع",
        _then("See your delivery.", "Voir votre livraison.", "اطّلع على التوصيل."),
    ),
    "payment.captured:posting": _say(
        "Payment confirmed: your parcel is published",
        "Paiement confirmé : votre colis est publié",
        "تم تأكيد الدفع ونُشر طردك",
        _SEE_REQUEST,
    ),
    "payment.captured:pending_approval": _say(
        "Payment received: we are checking your parcel",
        "Paiement reçu : nous vérifions votre colis",
        "تم استلام الدفع ونحن نراجع طردك",
        _then(
            "Travelers will see it once our team approves it.",
            "Les voyageurs le verront dès que notre équipe l’aura approuvé.",
            "سيراه المسافرون بعد موافقة فريقنا.",
        ),
    ),
    "payment.captured:boost": _say(
        "Boost paid",
        "Boost payé",
        "تم دفع التعزيز",
        _SEE_REQUEST,
    ),
    "payment.captured:traveler": _say(
        "The parcel is paid: you can collect it",
        "Le colis est payé : vous pouvez le récupérer",
        "دُفع ثمن نقل الطرد ويمكنك استلامه",
        _then(
            "{who} has paid in full. Agree on the pickup.",
            "{who} a tout payé. Convenez de la remise.",
            "المبلغ مدفوع كاملًا من قِبل {who}. اتفقا على موعد الاستلام.",
        ),
    ),
    "payment.refunded": _say(
        "Your refund is on its way",
        "Votre remboursement est en route",
        "المبلغ المسترد في طريقه إليك",
        _then("See your payments.", "Voir vos paiements.", "اطّلع على مدفوعاتك."),
    ),
    "payment.refunded:boost": _say(
        "Your Boost refund is on its way",
        "Le remboursement de votre Boost est en route",
        "المبلغ المسترد للتعزيز في طريقه إليك",
        _then("See your payments.", "Voir vos paiements.", "اطّلع على مدفوعاتك."),
    ),
    "payment.failed": _say(
        "Your payment did not go through",
        "Votre paiement n’a pas abouti",
        "لم يكتمل الدفع",
        _then(
            "Try again or choose another way to pay.",
            "Réessayez ou choisissez un autre moyen de paiement.",
            "أعد المحاولة أو اختر طريقة دفع أخرى.",
        ),
    ),
    "payment.failed:boost": _say(
        "Your Boost payment did not go through",
        "Le paiement de votre Boost n’a pas abouti",
        "لم يكتمل دفع التعزيز",
        _then(
            "Try again or choose another way to pay.",
            "Réessayez ou choisissez un autre moyen de paiement.",
            "أعد المحاولة أو اختر طريقة دفع أخرى.",
        ),
    ),
    # the delivery
    "match.in_transit": _say(
        "{who} has collected the parcel",
        "{who} a récupéré le colis",
        "الطرد الآن مع {who}",
        _FOLLOW,
    ),
    "handover.delivery_code_available": _say(
        "Your delivery code is ready",
        "Votre code de livraison est prêt",
        "رمز التسليم جاهز",
        _then(
            "Open it when the recipient is ready.",
            "Ouvrez-le lorsque le destinataire est prêt.",
            "افتحه عندما يكون المستلم جاهزًا.",
        ),
    ),
    "handover.delivery_confirmed:sender": _say(
        "{who} delivered the parcel",
        "{who} a livré le colis",
        "تم تسليم الطرد من قِبل {who}",
        _then(
            "Something wrong? Report it now.",
            "Un problème ? Signalez-le maintenant.",
            "هل من مشكلة؟ أبلغ عنها الآن.",
        ),
    ),
    "handover.delivery_confirmed:traveler": _say(
        "Parcel delivered",
        "Colis livré",
        "تم تسليم الطرد",
        _then("See the delivery.", "Voir la livraison.", "اطّلع على التوصيل."),
    ),
    "match.completed": _say(
        "Delivery complete",
        "Livraison terminée",
        "اكتمل التوصيل",
        _then(
            "See the finished delivery.",
            "Voir la livraison terminée.",
            "اطّلع على التوصيل المكتمل.",
        ),
    ),
    "deal.updated": _say(
        "Delivery updated",
        "Livraison mise à jour",
        "تم تحديث التوصيل",
        _then("See the delivery.", "Voir la livraison.", "اطّلع على التوصيل."),
    ),
    "deal.cancelled": _say(
        "The delivery was cancelled",
        "La livraison a été annulée",
        "أُلغي التوصيل",
        _then(
            "See the details and any refund.",
            "Voir les détails et un éventuel remboursement.",
            "اطّلع على التفاصيل وأي استرداد.",
        ),
    ),
    "deal.cancelled:named": _say(
        "{who} cancelled the delivery",
        "{who} a annulé la livraison",
        "تم إلغاء التوصيل من قِبل {who}",
        _then(
            "See the details and any refund.",
            "Voir les détails et un éventuel remboursement.",
            "اطّلع على التفاصيل وأي استرداد.",
        ),
    ),
    "deal.progress_reported": _say(
        "{who} shared news of the trip",
        "{who} a donné des nouvelles du trajet",
        "مستجدات الرحلة من {who}",
        _FOLLOW,
    ),
    "deal.progress_reported:estimate": _say(
        "{who} gave a new time for the trip",
        "{who} a indiqué un nouvel horaire",
        "موعد جديد للرحلة من {who}",
        _then("See the new time.", "Voir le nouvel horaire.", "اطّلع على الموعد الجديد."),
    ),
    "deal.progress_reported:at_port": _say(
        "{who} is at the port with your parcel",
        "{who} est au port avec votre colis",
        "طردك في الميناء مع {who}",
        _FOLLOW,
    ),
    "deal.progress_reported:departed": _say(
        "{who} has left {city} with your parcel",
        "{who} a quitté {city} avec votre colis",
        "غادر طردك {city} مع {who}",
        _FOLLOW,
    ),
    "deal.progress_reported:boarded": _say(
        "{who} is on the plane from {city} with your parcel",
        "{who} prend l’avion depuis {city} avec votre colis",
        "طردك على متن الطائرة من {city} مع {who}",
        _FOLLOW,
    ),
    "deal.progress_reported:arrived": _say(
        "{who} has reached {city} with your parcel",
        "{who} a atteint {city} avec votre colis",
        "وصل طردك إلى {city} مع {who}",
        _FOLLOW,
    ),
    "handover.pickup_difference": _say(
        "Is this your parcel?",
        "Est-ce bien votre colis ?",
        "هل هذا طردك؟",
        _then(
            "{who} took a new photo of it. Look and answer.",
            "{who} en a pris une nouvelle photo. Regardez et répondez.",
            "صورة جديدة له من {who}. اطّلع عليها وأجب.",
        ),
    ),
    "deal.problem_reported": _say(
        "{who} reported a problem",
        "{who} a signalé un problème",
        "بلاغ عن مشكلة من {who}",
        _then("See it and answer.", "Voir et répondre.", "اطّلع عليها وردّ."),
    ),
    "dispute.opened": _say(
        "A dispute was opened",
        "Un litige a été ouvert",
        "تم فتح نزاع",
        _then(
            "The payout is paused while we review it.",
            "Le versement est suspendu pendant l’examen.",
            "تحويل الأرباح معلّق أثناء المراجعة.",
        ),
    ),
    "dispute.opened:named": _say(
        "{who} opened a dispute",
        "{who} a ouvert un litige",
        "تم فتح نزاع من قِبل {who}",
        _then(
            "The payout is paused while we review it.",
            "Le versement est suspendu pendant l’examen.",
            "تحويل الأرباح معلّق أثناء المراجعة.",
        ),
    ),
    "dispute.resolved": _say(
        "We have decided on your dispute",
        "Nous avons rendu notre décision sur votre litige",
        "أصدرنا قرارنا في النزاع",
        _then("See the outcome.", "Voir le résultat.", "اطّلع على النتيجة."),
    ),
    # the trip
    "journey.leg_reminder": _say(
        "How is your trip going?",
        "Où en est votre trajet ?",
        "كيف تسير رحلتك؟",
        _CONFIRM_STEP,
    ),
    "journey.leg_reminder:departed:FLIGHT": _say(
        "Have you boarded your flight?",
        "Avez-vous embarqué dans votre avion ?",
        "هل صعدت إلى طائرتك؟",
        _CONFIRM_STEP,
    ),
    "journey.leg_reminder:arrived:FLIGHT": _say(
        "Have you landed?", "Avez-vous atterri ?", "هل هبطت؟", _CONFIRM_STEP
    ),
    "journey.leg_reminder:departed:DRIVE": _say(
        "Have you set off?", "Êtes-vous parti ?", "هل انطلقت؟", _CONFIRM_STEP
    ),
    "journey.leg_reminder:arrived:DRIVE": _say(
        "Have you arrived?", "Êtes-vous arrivé ?", "هل وصلت؟", _CONFIRM_STEP
    ),
    "journey.leg_reminder:departed:SEA": _say(
        "Has your ferry left?",
        "Votre ferry est-il parti ?",
        "هل غادرت العبّارة؟",
        _CONFIRM_STEP,
    ),
    "journey.leg_reminder:arrived:SEA": _say(
        "Has your ferry arrived?",
        "Votre ferry est-il arrivé ?",
        "هل وصلت العبّارة؟",
        _CONFIRM_STEP,
    ),
    "journey.schedule_change_proposed": _say(
        "{who} wants to change the trip times",
        "{who} souhaite changer les horaires du trajet",
        "طلب من {who} لتغيير مواعيد الرحلة",
        _then(
            "Accept or decline the new times.",
            "Acceptez ou refusez les nouveaux horaires.",
            "اقبل المواعيد الجديدة أو ارفضها.",
        ),
    ),
    "journey.schedule_change_answered": _say(
        "{who} answered about the new times",
        "{who} a répondu aux nouveaux horaires",
        "ردّ من {who} على المواعيد الجديدة",
        _then("See what comes next.", "Voir la suite.", "اطّلع على الخطوة التالية."),
    ),
    "journey.schedule_change_answered:accepted": _say(
        "{who} accepted your new times",
        "{who} a accepté vos nouveaux horaires",
        "موافقة من {who} على مواعيدك الجديدة",
        _then("See your trip.", "Voir votre trajet.", "اطّلع على رحلتك."),
    ),
    "journey.schedule_change_answered:declined": _say(
        "{who} declined your new times",
        "{who} a refusé vos nouveaux horaires",
        "رفض من {who} لمواعيدك الجديدة",
        _then("See what comes next.", "Voir la suite.", "اطّلع على الخطوة التالية."),
    ),
    "journey.schedule_change_applied:sender": _say(
        "{who} has new trip times",
        "{who} a de nouveaux horaires de trajet",
        "لدى {who} مواعيد جديدة للرحلة",
        _then(
            "See the new times for your parcel.",
            "Voir les nouveaux horaires pour votre colis.",
            "اطّلع على المواعيد الجديدة لطردك.",
        ),
    ),
    "journey.schedule_change_applied:traveler": _say(
        "Your new trip times are confirmed",
        "Vos nouveaux horaires sont confirmés",
        "تم تأكيد مواعيد رحلتك الجديدة",
        _then("See your trip.", "Voir votre trajet.", "اطّلع على رحلتك."),
    ),
    "journey.schedule_change_withdrawn": _say(
        "The change of trip times was dropped",
        "Le changement d’horaires est abandonné",
        "أُلغي تغيير مواعيد الرحلة",
        _then(
            "The earlier times still apply.",
            "Les horaires précédents restent valables.",
            "المواعيد السابقة ما زالت سارية.",
        ),
    ),
    # the reader's account
    "kyc.status_changed": _say(
        "Your ID check was updated",
        "Votre vérification d’identité a avancé",
        "تم تحديث التحقق من هويتك",
        _SEE_DECISION,
    ),
    "kyc.status_changed:approved": _say(
        "Your ID is verified",
        "Votre identité est vérifiée",
        "تم التحقق من هويتك",
        _then(
            "You can now publish trips.",
            "Vous pouvez maintenant publier des trajets.",
            "يمكنك الآن نشر الرحلات.",
        ),
    ),
    "kyc.status_changed:rejected": _say(
        "Your ID check was not accepted",
        "Votre vérification d’identité n’a pas été acceptée",
        "لم يُقبل التحقق من هويتك",
        _SEE_DECISION,
    ),
    "kyc.status_changed:resubmission_requested": _say(
        "We need a new photo of your ID",
        "Nous avons besoin d’une nouvelle photo de votre pièce d’identité",
        "نحتاج إلى صورة جديدة لوثيقة هويتك",
        _UPLOAD_AGAIN,
    ),
    "kyc.status_changed:trip_live": _TRIP_LIVE,
    "leg_proof.status_changed:trip_live": _TRIP_LIVE,
    "leg_proof.status_changed": _say(
        "Your ticket was checked",
        "Votre billet a été vérifié",
        "تمت مراجعة تذكرتك",
        _SEE_DECISION,
    ),
    "leg_proof.status_changed:FLIGHT:approved": _say(
        "Your flight ticket is approved",
        "Votre billet d’avion est approuvé",
        "تمت الموافقة على تذكرة الطيران",
        _TICKET_OK,
    ),
    "leg_proof.status_changed:FLIGHT:rejected": _say(
        "Your flight ticket was not accepted",
        "Votre billet d’avion n’a pas été accepté",
        "لم تُقبل تذكرة الطيران",
        _SEE_DECISION,
    ),
    "leg_proof.status_changed:FLIGHT:resubmission_requested": _say(
        "We need a new flight ticket",
        "Nous avons besoin d’un nouveau billet d’avion",
        "نحتاج إلى تذكرة طيران جديدة",
        _UPLOAD_TICKET_AGAIN,
    ),
    "leg_proof.status_changed:SEA:approved": _say(
        "Your ferry ticket is approved",
        "Votre billet de ferry est approuvé",
        "تمت الموافقة على تذكرة العبّارة",
        _FERRY_OK,
    ),
    "leg_proof.status_changed:SEA:rejected": _say(
        "Your ferry ticket was not accepted",
        "Votre billet de ferry n’a pas été accepté",
        "لم تُقبل تذكرة العبّارة",
        _SEE_DECISION,
    ),
    "leg_proof.status_changed:SEA:resubmission_requested": _say(
        "We need a new ferry ticket",
        "Nous avons besoin d’un nouveau billet de ferry",
        "نحتاج إلى تذكرة عبّارة جديدة",
        _UPLOAD_TICKET_AGAIN,
    ),
    "payout.status_changed": _say(
        "Your payout was updated",
        "Votre versement a été mis à jour",
        "تم تحديث تحويل أرباحك",
        _SEE_PAYOUT,
    ),
    "payout.status_changed:eligible": _say(
        "Your payout is ready to be sent",
        "Votre versement est prêt à être envoyé",
        "تحويل أرباحك جاهز للإرسال",
        _SEE_PAYOUT,
    ),
    "payout.status_changed:setup_required": _say(
        "Tell us where to send your money",
        "Indiquez-nous où envoyer votre argent",
        "أخبرنا أين نرسل أموالك",
        _then(
            "Set up your payout to be paid for this delivery.",
            "Configurez votre versement pour être payé pour cette livraison.",
            "أكمل إعداد تحويل الأرباح لتستلم مقابل هذا التوصيل.",
        ),
    ),
    "payout.status_changed:needs_attention": _say(
        "Your payout is blocked for now",
        "Votre versement est bloqué pour le moment",
        "تحويل أرباحك متوقف حاليًا",
        _then("See what to do.", "Voir quoi faire.", "اطّلع على ما يجب فعله."),
    ),
    "payout.status_changed:processing": _say(
        "We are preparing your payout",
        "Nous préparons votre versement",
        "نُجهّز تحويل أرباحك",
        _SEE_PAYOUT,
    ),
    "payout.status_changed:sent": _say(
        "Your payout was sent",
        "Votre versement a été envoyé",
        "أُرسل تحويل أرباحك",
        _SEE_PAYOUT,
    ),
    "payout.status_changed:paid": _say(
        "You have been paid",
        "Vous avez été payé",
        "تم دفع أرباحك",
        _SEE_PAYOUT,
    ),
    "payout.status_changed:returned": _say(
        "Your bank sent your payout back",
        "Votre banque a renvoyé votre versement",
        "أعاد بنكك تحويل أرباحك إلينا",
        _then(
            "You are still owed this money. Check your bank details.",
            "Cet argent vous est toujours dû. Vérifiez vos coordonnées bancaires.",
            "ما زال هذا المبلغ مستحقًا لك. راجع بياناتك البنكية.",
        ),
    ),
    "payout.status_changed:profile_ready": _say(
        "Your payout method is ready",
        "Votre moyen de versement est prêt",
        "طريقة تحويل أرباحك جاهزة",
        _then(
            "You can now be paid for deliveries.",
            "Vous pouvez maintenant être payé pour vos livraisons.",
            "يمكنك الآن استلام مقابل توصيلاتك.",
        ),
    ),
    "payout.status_changed:profile_needs_attention": _say(
        "Your payout method needs a correction",
        "Votre moyen de versement est à corriger",
        "طريقة تحويل أرباحك تحتاج إلى تصحيح",
        _then("See what to do.", "Voir quoi faire.", "اطّلع على ما يجب فعله."),
    ),
    "payout.status_changed:bank_changed": _say(
        "Your payout bank account was changed",
        "Le compte bancaire de vos versements a été modifié",
        "تم تغيير الحساب المصرفي لتحويل أرباحك",
        _then(
            "If it was not you, contact us now.",
            "Si ce n’est pas vous, contactez-nous maintenant.",
            "إذا لم تكن أنت من غيّره، تواصل معنا الآن.",
        ),
    ),
    "payout.status_changed:requirements_needed": _say(
        "Stripe needs more information for your payouts",
        "Stripe a besoin d’une information pour vos versements",
        "تحتاج Stripe إلى معلومات إضافية لتحويل أرباحك",
        _then(
            "Open Wassla to add what is missing.",
            "Ouvrez Wassla pour ajouter ce qui manque.",
            "افتح Wassla لإضافة ما ينقص.",
        ),
    ),
    "payout.status_changed:requirements_deadline_7d": _say(
        "7 days left to update your payout account",
        "Plus que 7 jours pour mettre à jour votre compte de versement",
        "تبقّى 7 أيام لتحديث حساب استلام أرباحك",
        _then(
            "Add the missing information in Wassla before payouts are paused.",
            "Ajoutez les informations manquantes dans Wassla avant la suspension des versements.",
            "أضف المعلومات الناقصة في Wassla قبل إيقاف التحويلات مؤقتًا.",
        ),
    ),
    "payout.status_changed:requirements_deadline_1d": _say(
        "1 day left to update your payout account",
        "Plus que 1 jour pour mettre à jour votre compte de versement",
        "تبقّى يوم واحد لتحديث حساب استلام أرباحك",
        _then(
            "Add the missing information in Wassla today so payouts stay active.",
            "Ajoutez les informations manquantes dans Wassla aujourd’hui pour éviter la suspension des versements.",
            "أضف المعلومات الناقصة في Wassla اليوم حتى تستمر التحويلات.",
        ),
    ),
    "payout.status_changed:payouts_paused": _say(
        "Your payouts are paused",
        "Vos versements sont suspendus",
        "تم إيقاف تحويل أرباحك مؤقتًا",
        _then(
            "Stripe needs information from you. Open Wassla to update your payout account.",
            "Stripe a besoin d’informations de votre part. Ouvrez Wassla pour mettre à jour votre compte.",
            "تحتاج Stripe إلى معلومات منك. افتح Wassla لتحديث حساب استلام أرباحك.",
        ),
    ),
    # discovery
    "discovery.route_alert": _say(
        "Something new matches your alert",
        "Une nouveauté correspond à votre alerte",
        "جديد يطابق تنبيهك",
        _then("See it.", "La voir.", "اطّلع عليه."),
    ),
    "discovery.route_alert:trip": _say(
        "{who} posted a trip that matches your alert",
        "{who} a publié un trajet qui correspond à votre alerte",
        "رحلة جديدة من {who} تطابق تنبيهك",
        _then(
            "Ask them to carry your parcel.",
            "Demandez-lui de transporter votre colis.",
            "اطلب نقل طردك.",
        ),
    ),
    "discovery.route_alert:parcel": _say(
        "{who} posted a parcel that matches your alert",
        "{who} a publié un colis qui correspond à votre alerte",
        "طرد جديد من {who} يطابق تنبيهك",
        _then("See the parcel.", "Voir le colis.", "اطّلع على الطرد."),
    ),
    "discovery.traveler_interested": _say(
        "{who} can carry your parcel",
        "{who} peut transporter votre colis",
        "اهتمام من {who} بنقل طردك",
        _then(
            "See the trip and send a request.",
            "Voir le trajet et envoyer une demande.",
            "اطّلع على الرحلة وأرسل طلبًا.",
        ),
    ),
    "discovery.request_fits_trip": _say(
        "A new parcel fits your trip",
        "Un nouveau colis correspond à votre trajet",
        "طرد جديد يناسب رحلتك",
        _then(
            "See it and say you can carry it.",
            "Voir le colis et dire que vous pouvez le prendre.",
            "اطّلع عليه وأخبر المُرسِل أنك تستطيع نقله.",
        ),
    ),
    "discovery.trip_fits_request": _say(
        "A new trip fits your parcel",
        "Un nouveau trajet correspond à votre colis",
        "رحلة جديدة تناسب طردك",
        _then(
            "See it and ask the traveler.",
            "Voir le trajet et demander au voyageur.",
            "اطّلع عليها واطلب نقل طردك.",
        ),
    ),
    "discovery.requests_waiting": _say(
        "{count} parcels fit your trip",
        "{count} colis correspondent à votre trajet",
        # No noun agrees with the number: Arabic has four plural forms.
        "طرود تناسب رحلتك: {count}",
        _then(
            "See them and say which ones you can carry.",
            "Voir les colis et dire lesquels vous pouvez prendre.",
            "اطّلع عليها وأخبر المُرسِلين بما تستطيع نقله.",
        ),
    ),
    "discovery.requests_waiting:one": _say(
        "A parcel fits your trip",
        "Un colis correspond à votre trajet",
        "طرد يناسب رحلتك",
        _then(
            "See it and say you can carry it.",
            "Voir le colis et dire que vous pouvez le prendre.",
            "اطّلع عليه وأخبر المُرسِل أنك تستطيع نقله.",
        ),
    ),
    # messages: that there is one, never its words (a chat can hold a code or
    # an address)
    "chat.message.new": _say(
        "{who} sent you a message",
        "{who} vous a envoyé un message",
        "رسالة جديدة من {who}",
    ),
    "chat.message.new:photo": _say(
        "{who} sent you a photo",
        "{who} vous a envoyé une photo",
        "صورة جديدة من {who}",
    ),
    "support.message.new": _say(
        "Wassla Support answered you",
        "Le support Wassla vous a répondu",
        "ردّ عليك دعم Wassla",
        _then("Read the answer.", "Lire la réponse.", "اقرأ الردّ."),
    ),
}

#: What an approved check did for the trip (`apps.trips.services`), said in
#: place of the usual next step. A trip that went live has a title of its own.
_TRIPS = {
    "ready": _then(
        "Everything is approved. Publish your trip when you want.",
        "Tout est approuvé. Publiez votre trajet quand vous voulez.",
        "تمت الموافقة على كل شيء. انشر رحلتك متى شئت.",
    ),
    "id_missing": _then(
        "Your trip is not live yet: verify your identity.",
        "Votre trajet n’est pas encore en ligne : vérifiez votre identité.",
        "لم تُنشر رحلتك بعد: تحقق من هويتك.",
    ),
    "id_review": _then(
        "Your trip is not live yet: we are still checking your ID.",
        "Votre trajet n’est pas encore en ligne : nous vérifions encore votre identité.",
        "لم تُنشر رحلتك بعد: ما زلنا نتحقق من هويتك.",
    ),
    "ticket_missing": _then(
        "Your trip is not live yet: add the missing ticket.",
        "Votre trajet n’est pas encore en ligne : ajoutez le billet manquant.",
        "لم تُنشر رحلتك بعد: أضف التذكرة الناقصة.",
    ),
    "ticket_review": _then(
        "Your trip is not live yet: we are still checking a ticket.",
        "Votre trajet n’est pas encore en ligne : nous vérifions encore un billet.",
        "لم تُنشر رحلتك بعد: ما زلنا نراجع إحدى التذاكر.",
    ),
    "arrival_missing": _then(
        "Your trip is not live yet: add the arrival time.",
        "Votre trajet n’est pas encore en ligne : ajoutez l’heure d’arrivée.",
        "لم تُنشر رحلتك بعد: أضف وقت الوصول.",
    ),
    "departed": _then(
        "Your trip was not posted: its departure time has passed.",
        "Votre trajet n’a pas été publié : l’heure de départ est passée.",
        "لم تُنشر رحلتك: فات موعد المغادرة.",
    ),
    "blocked": _then(
        "Your trip is not live yet. Open it to see why.",
        "Votre trajet n’est pas encore en ligne. Ouvrez-le pour voir pourquoi.",
        "لم تُنشر رحلتك بعد. افتحها لمعرفة السبب.",
    ),
}

#: What a problem report says, as the start of the notice's next step.
_PROBLEMS = {
    "sender_unavailable": _then(
        "You were not at the pickup.",
        "Vous n’étiez pas à la remise.",
        "لم تكن في موعد التسليم.",
    ),
    "traveler_no_show": _then(
        "You did not come to the pickup.",
        "Vous n’êtes pas venu récupérer le colis.",
        "لم تأتِ لاستلام الطرد.",
    ),
    "pickup_refused": _then(
        "The parcel was refused at pickup.",
        "Le colis a été refusé à la remise.",
        "رُفض الطرد عند الاستلام.",
    ),
    "parcel_lost": _then("The parcel is lost.", "Le colis est perdu.", "ضاع الطرد."),
    "parcel_stolen": _then(
        "The parcel was stolen.", "Le colis a été volé.", "سُرق الطرد."
    ),
    "parcel_seized": _then(
        "The parcel was seized.", "Le colis a été saisi.", "صودر الطرد."
    ),
    "parcel_delayed": _then(
        "The parcel is late.", "Le colis est en retard.", "تأخر الطرد."
    ),
    "not_delivered": _then(
        "The parcel was not delivered.",
        "Le colis n’a pas été livré.",
        "لم يُسلَّم الطرد.",
    ),
    "recipient_unavailable": _then(
        "The recipient is not available.",
        "Le destinataire n’est pas disponible.",
        "المستلم غير متاح.",
    ),
    "parcel_mismatch": _then(
        "The parcel is not as described.",
        "Le colis ne correspond pas à la description.",
        "الطرد لا يطابق الوصف.",
    ),
    "parcel_damaged": _then(
        "The parcel is damaged.", "Le colis est abîmé.", "الطرد متضرر."
    ),
    "trip_disrupted": _then(
        "The trip is cancelled or late.",
        "Le trajet est annulé ou en retard.",
        "أُلغيت الرحلة أو تأخرت.",
    ),
    "customs_delay": _then(
        "The parcel is held at customs.",
        "Le colis est retenu à la douane.",
        "الطرد محتجز في الجمارك.",
    ),
}


# --- the facts ---------------------------------------------------------------


@dataclass(frozen=True)
class _Facts:
    """Every row a set of notices names, read once."""

    matches: dict[int, Any]
    deals: dict[int, Any]
    requests: dict[int, Any]
    journeys: dict[int, Any]
    legs: dict[int, list]

    def pair(self, event: Event):
        """The match or deal between the reader and one other member, or None."""

        row = self.deals.get(event.ids.get("deal_id")) or self.matches.get(
            event.ids.get("match_id")
        )
        if row is None or event.reader_id not in (row.sender_id, row.traveler_id):
            return None
        return row


def _load(events: list[Event]) -> _Facts:
    from apps.deals.models import Deal
    from apps.matching.models import Match
    from apps.parcels.models import DeliveryRequest
    from apps.trips.models import Journey, JourneyLeg

    wanted: dict[str, set[int]] = defaultdict(set)
    for event in events:
        for name, value in event.ids.items():
            wanted[name].add(value)

    def read(model, name, *related):
        ids = wanted[name]
        return (
            {row.pk: row for row in model.objects.select_related(*related).filter(pk__in=ids)}
            if ids
            else {}
        )

    deals = read(Deal, "deal_id", "sender", "traveler")
    matches = read(Match, "match_id", "sender", "traveler")
    wanted["request_id"].update(deal.delivery_request_id for deal in deals.values())
    wanted["request_id"].update(match.parcel_id for match in matches.values())
    requests = read(DeliveryRequest, "request_id", "sender")
    journeys = read(Journey, "journey_id", "traveler")
    legs: dict[int, list] = defaultdict(list)
    if wanted["journey_id"]:
        for leg in JourneyLeg.objects.filter(
            journey_id__in=wanted["journey_id"]
        ).order_by("journey_id", "position"):
            legs[leg.journey_id].append(leg)
    attach_places(
        (requests.values(), "pickup_place", "delivery_place"),
        (
            [leg for rows in legs.values() for leg in rows],
            "origin_place",
            "destination_place",
        ),
    )
    return _Facts(matches, deals, requests, journeys, legs)


# --- the words ---------------------------------------------------------------


def _lower(payload: dict, name: str) -> str:
    return str(payload.get(name) or "").strip().lower()


def _variant(event: Event, *, as_sender: bool, counterpart_id: int | None) -> str:
    """What tells two notices of one channel apart, or ``""``."""

    payload, channel = event.payload, event.channel
    side = "sender" if as_sender else "traveler"
    status = _lower(payload, "status")
    if channel == channels.PARCEL_CANCELLED:
        return status
    if channel == channels.OFFER_UPDATED:
        reason = status or _lower(payload, "reason")
        if reason in ("withdrawn", "cancelled"):
            reason = "closed"
        return reason if reason in ("declined", "offer_total_changed") else f"{reason}_{side}"
    if channel == channels.PAYMENT_CAPTURED:
        if counterpart_id is not None and not as_sender:
            return "traveler"
        if _lower(payload, "request_status") == "pending_approval":
            return "pending_approval"
        purpose = _lower(payload, "purpose")
        return "posting" if purpose == "posting_deposit" else purpose
    if channel in (channels.PAYMENT_REFUNDED, channels.PAYMENT_FAILED):
        return _lower(payload, "purpose")
    if channel in (
        channels.OFFER_ECONOMICS_CHANGED,
        channels.HANDOVER_DELIVERY_CONFIRMED,
        channels.JOURNEY_SCHEDULE_CHANGE_APPLIED,
    ):
        return side
    if channel in (channels.DEAL_CANCELLED, channels.DISPUTE_OPENED):
        return (
            "named"
            if counterpart_id is not None and payload.get("actor_id") == counterpart_id
            else ""
        )
    if channel == channels.DEAL_PROGRESS_REPORTED:
        kind = _lower(payload, "progress_kind")
        flight = str(payload.get("mode") or "").upper() == "FLIGHT"
        return "boarded" if kind == "departed" and flight else kind
    if channel == channels.JOURNEY_LEG_REMINDER:
        return f"{_lower(payload, 'progress_kind')}:{str(payload.get('mode') or '').upper()}"
    if channel == channels.JOURNEY_SCHEDULE_CHANGE_ANSWERED:
        return _lower(payload, "consent_state")
    if channel == channels.DISCOVERY_REQUESTS_WAITING:
        return "one" if _lower(payload, "count") == "1" else ""
    if (
        channel in (channels.KYC_STATUS_CHANGED, channels.LEG_PROOF_STATUS_CHANGED)
        and _lower(payload, "trip") == "live"
    ):
        return "trip_live"
    if channel == channels.KYC_STATUS_CHANGED:
        return _lower(payload, "outcome") or status
    if channel == channels.LEG_PROOF_STATUS_CHANGED:
        outcome = _lower(payload, "outcome") or status
        return f"{str(payload.get('mode') or '').upper()}:{outcome}"
    if channel == channels.PAYOUT_STATUS_CHANGED:
        return _lower(payload, "event") or status
    if channel == channels.DISCOVERY_ROUTE_ALERT:
        if "journey_id" in event.ids:
            return "trip"
        return "parcel" if "request_id" in event.ids else ""
    if channel == channels.CHAT_MESSAGE_NEW:
        return "photo" if payload.get("has_photo") else ""
    return ""


def _isolated(value: str, language: str) -> str:
    """``value`` kept whole inside a sentence that runs the other way."""

    runs_right_to_left = any(
        unicodedata.bidirectional(character) in ("R", "AL") for character in value
    )
    return value if runs_right_to_left == (language == "ar") else f"\u2068{value}\u2069"


def _clean(value: str) -> str:
    """Member-written text on one line, without characters that hide or reorder it."""

    printable = "".join(
        character
        for character in " ".join(value.split())
        if unicodedata.category(character) not in ("Cc", "Cf")
        or character in "\u200c\u200d"  # joiners some scripts and emoji need
    )
    return (
        printable if len(printable) <= _TITLE_MAX else f"{printable[: _TITLE_MAX - 1].rstrip()}…"
    )


def _route(start: str, end: str, language: str) -> str:
    if not start or not end:
        return ""
    return _ROUTE[language].format(
        start=_isolated(start, language), end=_isolated(end, language)
    )


def _is_listed(request) -> bool:
    return request.status == request.Status.OPEN and request.hidden_at is None


def _is_sensitive(request) -> bool:
    from apps.parcels.projection import parcel_category_keys

    return request.requires_approval or "medicine" in parcel_category_keys(request)


def _word(event: Event, facts: _Facts, *, lock_screen: bool) -> Notice:
    from apps.matching.find_travelers import first_name
    from apps.trips.models import Journey

    language, channel = event.language, event.channel
    pair = facts.pair(event)
    request = facts.requests.get(
        event.ids.get("request_id")
        or getattr(pair, "delivery_request_id", None)
        or getattr(pair, "parcel_id", None)
    )
    journey = facts.journeys.get(event.ids.get("journey_id"))
    legs = facts.legs.get(journey.pk, []) if journey is not None else []
    leg = next((row for row in legs if row.pk == event.ids.get("leg_id")), None)

    own_request = request is not None and request.sender_id == event.reader_id
    party = own_request or pair is not None
    if request is not None and not party and not _is_listed(request):
        request = None
    own_journey = journey is not None and journey.traveler_id == event.reader_id
    if (
        journey is not None
        and pair is None
        and not own_journey
        and journey.status != Journey.Status.ACTIVE
    ):
        journey, legs, leg = None, [], None

    # Who the notice is about, seen from the reader.
    as_sender = pair.sender_id == event.reader_id if pair is not None else own_request
    member = None
    if pair is not None:
        member = pair.traveler if as_sender else pair.sender
    elif channel == channels.DISCOVERY_TRAVELER_INTERESTED:
        as_sender = True
        member = journey.traveler if journey is not None else None
    elif channel == channels.DISCOVERY_ROUTE_ALERT:
        as_sender = "journey_id" in event.ids
        shown = journey if as_sender else request
        if shown is not None:
            member = shown.traveler if as_sender else shown.sender

    variant = _variant(
        event, as_sender=as_sender, counterpart_id=member.pk if member is not None else None
    )
    copy = _COPY.get(f"{channel}:{variant}") or _COPY.get(channel)
    if copy is None:
        copy = _COPY[""]

    city = ""
    if leg is not None:
        city = city_name(
            leg.destination_place if variant == "arrived" else leg.origin_place
        )
    if variant == "trip_live" and legs:
        city = city_name(legs[-1].destination_place)
    if copy is _TRIP_LIVE and not city:
        copy = _TRIP_LIVE_NO_CITY
    if channel == channels.DEAL_PROGRESS_REPORTED and "{city}" in copy["en"][0] and not city:
        copy = _COPY[channel]
    name = _clean(first_name(member.full_name)) if member is not None else ""
    slots = {
        "who": _isolated(name, language)
        if name
        else _SOMEBODY["traveler" if as_sender else "sender"][language],
        "city": _isolated(city, language) if city else "",
        "count": _lower(event.payload, "count"),
    }
    title, next_step = (text.format(**slots) for text in copy[language])
    if channel == channels.DEAL_PROBLEM_REPORTED:
        problem = _PROBLEMS.get(_lower(event.payload, "problem_kind"))
        if problem:
            next_step = f"{problem[language]} {next_step}"
    if channel in (channels.KYC_STATUS_CHANGED, channels.LEG_PROOF_STATUS_CHANGED):
        trip = _TRIPS.get(_lower(event.payload, "trip"))
        if trip:
            next_step = trip[language]

    if leg is not None and channel == channels.JOURNEY_LEG_REMINDER:
        about = _route(city_name(leg.origin_place), city_name(leg.destination_place), language)
    elif request is not None:
        parcel = _clean(request.title)
        if lock_screen and (not party or _is_sensitive(request)):
            parcel = ""
        about = " · ".join(
            part
            for part in (
                _isolated(parcel, language) if parcel else "",
                _route(
                    city_name(request.pickup_place), city_name(request.delivery_place), language
                ),
            )
            if part
        )
    elif legs:
        about = _route(
            city_name(legs[0].origin_place), city_name(legs[-1].destination_place), language
        )
    else:
        about = ""
    return Notice(title, about, next_step)


def write(events: list[Event], *, lock_screen: bool) -> list[Notice]:
    """The text of each event for its reader, in the events' order."""

    facts = _load(events)
    notices = []
    for event in events:
        # A city's name follows the active language (`Place.localized_name`).
        with translation.override(event.language):
            notices.append(_word(event, facts, lock_screen=lock_screen))
    return notices
