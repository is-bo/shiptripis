"""Django-owned push registration, publication, and delivery feedback.

Business code publishes one authoritative notification event. This module
projects eligible per-user deliveries onto the existing ``notif:fcm`` Redis
stream; Firebase HTTP remains the Go notification service's responsibility.
"""

from __future__ import annotations

import json
import logging
from collections import defaultdict
from datetime import timedelta
from typing import Any
from uuid import UUID

import redis
from django.conf import settings
from django.db import IntegrityError, transaction
from django.db.models import Q
from django.utils import timezone

from apps.accounts.locks import lock_account
from apps.accounts.models import SignInSession
from apps.core import channels
from apps.core.languages import normalize_communication_language

from .models import (
    Notification,
    NotificationPreference,
    PushDevice,
    PushInstallationBinding,
)

logger = logging.getLogger(__name__)

_FCM_MAX_TOKENS = 500
_STREAM_MAXLEN = 10_000
_SAFE_DATA_FIELDS = frozenset(
    {
        "alert_id",
        "deal_id",
        "dispute_id",
        "journey_id",
        "leg_id",
        "match_id",
        "message_id",
        "notification_id",
        "offer_id",
        "parcel_id",
        "payment_order_id",
        "problem_id",
        "progress_kind",
        "proof_id",
        "request_id",
        "schedule_change_id",
        "submission_id",
        "thread_id",
        "mode",
    }
)

# category, Android channel, offline collapse key, localized (title, body).
# Every line says what happened and what to do in plain words, never a name,
# city, amount or code: a lock screen is not a trusted surface.
# Delivery-code issuance is deliberately absent: its event payload can contain
# the plaintext handover code.
_PUSH_SPECS: dict[str, tuple[str, str, str, dict[str, tuple[str, str]]]] = {
    "parcel.created": (
        "marketplace",
        "deliveries",
        "shiptrip_activity",
        {
            "en": (
                "Your request is live",
                "Open Wassla to find a traveler.",
            ),
            "fr": (
                "Votre demande est en ligne",
                "Ouvrez Wassla pour trouver un voyageur.",
            ),
            "ar": ("طلبك منشور الآن", "افتح Wassla للعثور على مسافر."),
        },
    ),
    "parcel.cancelled": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "Your request was cancelled",
                "No traveler can see it any more.",
            ),
            "fr": (
                "Votre demande a été annulée",
                "Les voyageurs ne la voient plus.",
            ),
            "ar": ("تم إلغاء طلبك", "لم يعد المسافرون يرونه."),
        },
    ),
    "parcel.deadline_passed": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "No traveler by your deadline",
                "Open Wassla to extend the deadline or get a full refund.",
            ),
            "fr": (
                "Aucun voyageur avant votre date limite",
                "Ouvrez Wassla pour prolonger le délai ou être remboursé.",
            ),
            "ar": (
                "لم يتقدّم أي مسافر قبل الموعد",
                "افتح Wassla لتمديد الموعد أو استرداد المبلغ كاملًا.",
            ),
        },
    ),
    "offer.created": (
        "marketplace",
        "deliveries",
        "shiptrip_activity",
        {
            "en": (
                "A sender asks you to carry a parcel",
                "Open Wassla to accept or decline.",
            ),
            "fr": (
                "Un expéditeur vous demande de transporter un colis",
                "Ouvrez Wassla pour accepter ou refuser.",
            ),
            "ar": (
                "يطلب منك أحد المُرسِلين نقل طرد",
                "افتح Wassla للقبول أو الرفض.",
            ),
        },
    ),
    "offer.updated": (
        "marketplace",
        "deliveries",
        "shiptrip_activity",
        {
            "en": (
                "The offer changed",
                "Open Wassla to see the latest.",
            ),
            "fr": (
                "L’offre a changé",
                "Ouvrez Wassla pour voir les dernières nouvelles.",
            ),
            "ar": ("تغيّر العرض", "افتح Wassla لمعرفة آخر المستجدات."),
        },
    ),
    # L12A. Sent once to the person who must answer a pending offer, before
    # its deadline. Same class as the offer itself.
    "offer.response_reminder": (
        "marketplace",
        "deliveries",
        "shiptrip_activity",
        {
            "en": (
                "An offer is waiting for your answer",
                "Open Wassla to accept or decline before it expires.",
            ),
            "fr": (
                "Une offre attend votre réponse",
                "Ouvrez Wassla pour accepter ou refuser avant son expiration.",
            ),
            "ar": (
                "عرض بانتظار ردّك",
                "افتح Wassla للقبول أو الرفض قبل انتهاء صلاحيته.",
            ),
        },
    ),
    "offer.accepted": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "Your offer was accepted",
                "Open Wassla to pay and confirm the delivery.",
            ),
            "fr": (
                "Votre offre a été acceptée",
                "Ouvrez Wassla pour payer et confirmer la livraison.",
            ),
            "ar": ("تم قبول عرضك", "افتح Wassla للدفع وتأكيد التوصيل."),
        },
    ),
    "payment.captured": (
        "essential",
        "payments",
        "",
        {
            "en": ("Payment confirmed", "Open Wassla to see your delivery."),
            "fr": ("Paiement confirmé", "Ouvrez Wassla pour voir votre livraison."),
            "ar": ("تم تأكيد الدفع", "افتح Wassla لرؤية التوصيل."),
        },
    ),
    "payment.refunded": (
        "essential",
        "payments",
        "",
        {
            "en": ("Refund sent", "Open Wassla to check your payments."),
            "fr": (
                "Remboursement envoyé",
                "Ouvrez Wassla pour vérifier vos paiements.",
            ),
            "ar": ("تم إرسال الاسترداد", "افتح Wassla لمراجعة مدفوعاتك."),
        },
    ),
    "payment.failed": (
        "essential",
        "payments",
        "",
        {
            "en": (
                "Payment failed",
                "Open Wassla to try again or choose another method.",
            ),
            "fr": (
                "Paiement échoué",
                "Ouvrez Wassla pour réessayer ou choisir un autre moyen.",
            ),
            "ar": (
                "تعذّر الدفع",
                "افتح Wassla لإعادة المحاولة أو اختيار طريقة أخرى.",
            ),
        },
    ),
    "match.in_transit": (
        "essential",
        "deliveries",
        "",
        {
            "en": ("Parcel collected", "Open Wassla to follow the delivery."),
            "fr": ("Colis récupéré", "Ouvrez Wassla pour suivre la livraison."),
            "ar": ("تم استلام الطرد", "افتح Wassla لمتابعة التوصيل."),
        },
    ),
    "match.completed": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "Delivery complete",
                "Open Wassla to see the finished delivery.",
            ),
            "fr": (
                "Livraison terminée",
                "Ouvrez Wassla pour voir la livraison terminée.",
            ),
            "ar": ("اكتمل التوصيل", "افتح Wassla لرؤية التوصيل المكتمل."),
        },
    ),
    "handover.delivery_code_available": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "Delivery code ready",
                "Open Wassla when the recipient is ready.",
            ),
            "fr": (
                "Code de livraison prêt",
                "Ouvrez Wassla lorsque le destinataire est prêt.",
            ),
            "ar": ("رمز التسليم جاهز", "افتح Wassla عندما يكون المستلم جاهزًا."),
        },
    ),
    "handover.delivery_confirmed": (
        "essential",
        "deliveries",
        "",
        {
            "en": ("Parcel delivered", "Open Wassla to see the delivery."),
            "fr": ("Colis livré", "Ouvrez Wassla pour voir la livraison."),
            "ar": ("تم تسليم الطرد", "افتح Wassla لرؤية التوصيل."),
        },
    ),
    "kyc.status_changed": (
        "essential",
        "account",
        "",
        {
            "en": (
                "Identity check updated",
                "Open Wassla to see the decision.",
            ),
            "fr": (
                "Vérification d'identité mise à jour",
                "Ouvrez Wassla pour voir la décision.",
            ),
            "ar": ("تم تحديث التحقق من الهوية", "افتح Wassla لرؤية القرار."),
        },
    ),
    "leg_proof.status_changed": (
        "essential",
        "account",
        "",
        {
            "en": ("Ticket updated", "Open Wassla to see the decision."),
            "fr": (
                "Billet mis à jour",
                "Ouvrez Wassla pour voir la décision.",
            ),
            "ar": ("تم تحديث التذكرة", "افتح Wassla لرؤية القرار."),
        },
    ),
    # L5A. The traveler's statement about a leg carrying the sender's parcel.
    # Essential: the sender is following the parcel. Ids only, so no city or
    # schedule reaches a lock screen.
    "deal.progress_reported": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "Progress reported by your traveler",
                "Open Wassla to see where your parcel is.",
            ),
            "fr": (
                "Avancement signalé par votre voyageur",
                "Ouvrez Wassla pour voir où en est votre colis.",
            ),
            "ar": (
                "أبلغ مسافرُك عن تقدّم الرحلة",
                "افتح Wassla لمعرفة مكان طردك.",
            ),
        },
    ),
    # L5A. Asked of the traveler: did the leg depart or arrive. Essential,
    # because a funded parcel is waiting on the answer.
    "journey.leg_reminder": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "How is your trip going?",
                "Open Wassla to share your progress with senders.",
            ),
            "fr": (
                "Où en est votre trajet ?",
                "Ouvrez Wassla pour partager votre avancement avec les expéditeurs.",
            ),
            "ar": (
                "كيف تسير رحلتك؟",
                "افتح Wassla لمشاركة تقدّمك مع المُرسِلين.",
            ),
        },
    ),
    # The sender must say yes before the pickup code works: both people are
    # standing there. Ids only.
    "handover.pickup_difference": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "Is this your parcel?",
                "The traveler took a new photo of it. Open Wassla to confirm.",
            ),
            "fr": (
                "Est-ce bien votre colis ?",
                "Le voyageur en a pris une nouvelle photo. Ouvrez Wassla pour confirmer.",
            ),
            "ar": (
                "هل هذا طردك؟",
                "التقط المسافر صورة جديدة له. افتح Wassla للتأكيد.",
            ),
        },
    ),
    # L9A. The other party of a delivery reported a problem. Essential: a
    # no-show report or a damaged parcel needs an answer. Ids only.
    "deal.problem_reported": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "A problem was reported",
                "Open Wassla to see it and reply in chat.",
            ),
            "fr": (
                "Un problème a été signalé",
                "Ouvrez Wassla pour le voir et répondre dans la discussion.",
            ),
            "ar": ("تم الإبلاغ عن مشكلة", "افتح Wassla للاطلاع عليها والرد في المحادثة."),
        },
    ),
    # L9A schedule changes. Essential: a parcel's times are moving, and the
    # sender may have to answer. Ids only, never a time or a place.
    "journey.schedule_change_proposed": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "New trip times need your answer",
                "Open Wassla to accept or decline the change.",
            ),
            "fr": (
                "De nouveaux horaires attendent votre réponse",
                "Ouvrez Wassla pour accepter ou refuser le changement.",
            ),
            "ar": ("مواعيد جديدة تحتاج إلى ردّك", "افتح Wassla لقبول التغيير أو رفضه."),
        },
    ),
    "journey.schedule_change_answered": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "A sender answered the new times",
                "Open Wassla to see what happens next.",
            ),
            "fr": (
                "Un expéditeur a répondu aux nouveaux horaires",
                "Ouvrez Wassla pour voir la suite.",
            ),
            "ar": (
                "ردّ أحد المُرسِلين على المواعيد الجديدة",
                "افتح Wassla لمعرفة الخطوة التالية.",
            ),
        },
    ),
    "journey.schedule_change_applied": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "New trip times applied",
                "Open Wassla to see the updated trip.",
            ),
            "fr": (
                "Nouveaux horaires appliqués",
                "Ouvrez Wassla pour voir le trajet mis à jour.",
            ),
            "ar": ("تم تطبيق المواعيد الجديدة", "افتح Wassla لرؤية الرحلة المحدّثة."),
        },
    ),
    "journey.schedule_change_withdrawn": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "New times were withdrawn",
                "Open Wassla to see your trip.",
            ),
            "fr": (
                "Les nouveaux horaires ont été retirés",
                "Ouvrez Wassla pour voir votre trajet.",
            ),
            "ar": ("تم سحب المواعيد الجديدة", "افتح Wassla لرؤية رحلتك."),
        },
    ),
    "deal.cancelled": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "Delivery cancelled",
                "Open Wassla to see the details and any refund.",
            ),
            "fr": (
                "Livraison annulée",
                "Ouvrez Wassla pour voir les détails et un éventuel remboursement.",
            ),
            "ar": (
                "تم إلغاء التوصيل",
                "افتح Wassla لرؤية التفاصيل وأي استرداد.",
            ),
        },
    ),
    "dispute.opened": (
        "essential",
        "deliveries",
        "",
        {
            "en": (
                "Dispute opened",
                "Payout is paused while the dispute is reviewed. Open Wassla to see the case.",
            ),
            "fr": (
                "Litige ouvert",
                "Le versement est suspendu pendant l'examen du litige. Ouvrez Wassla pour voir le dossier.",
            ),
            "ar": (
                "تم فتح نزاع",
                "يُعلَّق تحويل الأرباح أثناء مراجعة النزاع. افتح Wassla لرؤية الملف.",
            ),
        },
    ),
    "dispute.resolved": (
        "essential",
        "deliveries",
        "",
        {
            "en": ("Dispute resolved", "Open Wassla to see the outcome."),
            "fr": ("Litige résolu", "Ouvrez Wassla pour voir le résultat."),
            "ar": ("تم حل النزاع", "افتح Wassla لمعرفة النتيجة."),
        },
    ),
    "payout.status_changed": (
        "essential",
        "payments",
        "",
        {
            "en": ("Payout updated", "Open Wassla to check your payout."),
            "fr": (
                "Versement mis à jour",
                "Ouvrez Wassla pour vérifier votre versement.",
            ),
            "ar": ("تم تحديث تحويل الأرباح", "افتح Wassla لمراجعة تحويل أرباحك."),
        },
    ),
    # L2A. Non-essential marketplace signals: a member who turned marketplace
    # push off still finds both in the bell inbox.
    "discovery.route_alert": (
        "marketplace",
        "deliveries",
        "shiptrip_activity",
        {
            "en": (
                "A new listing matches your route alert",
                "Open Wassla to see the trip or parcel.",
            ),
            "fr": (
                "Une nouvelle annonce correspond à votre alerte",
                "Ouvrez Wassla pour voir le trajet ou le colis.",
            ),
            "ar": (
                "إعلان جديد يطابق تنبيه مسارك",
                "افتح Wassla لرؤية الرحلة أو الطرد.",
            ),
        },
    ),
    "discovery.traveler_interested": (
        "marketplace",
        "deliveries",
        "shiptrip_activity",
        {
            "en": (
                "A traveler wants to carry your parcel",
                "Open Wassla to see their trip and ask them.",
            ),
            "fr": (
                "Un voyageur souhaite transporter votre colis",
                "Ouvrez Wassla pour voir son trajet et lui proposer.",
            ),
            "ar": (
                "مسافر يرغب في حمل طردك",
                "افتح Wassla لرؤية رحلته وطلب حمله.",
            ),
        },
    ),
    # L12A trip-fit alert (spec 17.2). Ids only, so a lock screen never shows
    # a route; the app reads the request's public preview.
    "discovery.request_fits_trip": (
        "marketplace",
        "deliveries",
        "shiptrip_activity",
        {
            "en": (
                "A parcel fits your trip",
                "Open Wassla to see it. The sender contacts you first.",
            ),
            "fr": (
                "Un colis correspond à votre trajet",
                "Ouvrez Wassla pour le voir. L'expéditeur vous contacte en premier.",
            ),
            "ar": (
                "طرد يناسب رحلتك",
                "افتح Wassla لرؤيته. يتواصل معك المُرسِل أولًا.",
            ),
        },
    ),
    "chat.message.new": (
        "messages",
        "messages",
        "shiptrip_messages",
        {
            "en": ("New message", "Open Wassla to read it and reply."),
            "fr": ("Nouveau message", "Ouvrez Wassla pour le lire et répondre."),
            "ar": ("رسالة جديدة", "افتح Wassla لقراءتها والردّ عليها."),
        },
    ),
    "support.message.new": (
        "messages",
        "messages",
        "shiptrip_messages",
        {
            "en": ("Wassla Support answered you", "Open Wassla to read the answer."),
            "fr": (
                "Le support Wassla vous a répondu",
                "Ouvrez Wassla pour lire la réponse.",
            ),
            "ar": ("ردّ عليك دعم Wassla", "افتح Wassla لقراءة الردّ."),
        },
    ),
}

_CHAT_PHOTO_PUSH_COPY: dict[str, tuple[str, str]] = {
    "en": ("New message", "Photo"),
    "fr": ("Nouveau message", "Photo"),
    "ar": ("رسالة جديدة", "صورة"),
}

_STATUS_PUSH_COPY: dict[
    tuple[str, str], dict[str, tuple[str, str]]
] = {
    # L12A: an offer reached its deadline unanswered. Told to both people;
    # neutral, because expiry leaves no mark on anyone (spec 17.1).
    ("offer.updated", "expired"): {
        "en": (
            "Offer expired",
            "It was not answered in time. Open Wassla to see your request.",
        ),
        "fr": (
            "Offre expirée",
            "Elle n'a pas reçu de réponse à temps. Ouvrez Wassla pour voir votre demande.",
        ),
        "ar": (
            "انتهت صلاحية العرض",
            "لم يُجب عليه في الوقت المحدد. افتح Wassla لرؤية طلبك.",
        ),
    },
    ("offer.updated", "offer_total_changed"): {
        "en": (
            "The sender lowered the Boost",
            "Open Wassla to review the new total before you answer.",
        ),
        "fr": (
            "L'expéditeur a réduit le Boost",
            "Ouvrez Wassla pour vérifier le nouveau total avant de répondre.",
        ),
        "ar": (
            "خفّض المُرسِل قيمة التعزيز",
            "افتح Wassla لمراجعة المجموع الجديد قبل الرد.",
        ),
    },
    ("kyc.status_changed", "approved"): {
        "en": ("Identity verified", "You can now publish trips on Wassla."),
        "fr": (
            "Identité vérifiée",
            "Vous pouvez maintenant publier des trajets sur Wassla.",
        ),
        "ar": ("تم التحقق من هويتك", "يمكنك الآن نشر الرحلات على Wassla."),
    },
    ("kyc.status_changed", "rejected"): {
        "en": (
            "Identity check needs attention",
            "Open Wassla to see the decision and what to do next.",
        ),
        "fr": (
            "Vérification d'identité : action requise",
            "Ouvrez Wassla pour voir la décision et la prochaine étape.",
        ),
        "ar": (
            "التحقق من الهوية يحتاج إلى إجراء",
            "افتح Wassla لرؤية القرار والخطوة التالية.",
        ),
    },
    # L6A: staff asked for a new upload rather than rejecting (spec 13). The
    # stored status is still rejected; the payload's `outcome` says which.
    ("kyc.status_changed", "resubmission_requested"): {
        "en": (
            "A new ID upload is needed",
            "Open Wassla to see why and upload your ID again.",
        ),
        "fr": (
            "Un nouvel envoi est nécessaire",
            "Ouvrez Wassla pour voir pourquoi et renvoyer votre pièce d'identité.",
        ),
        "ar": (
            "يلزم رفع وثيقة هوية جديدة",
            "افتح Wassla لمعرفة السبب وإعادة رفع وثيقة هويتك.",
        ),
    },
    ("parcel.cancelled", "rejected"): {
        "en": (
            "Your request was not approved",
            "A full refund has been started. Open Wassla to see the details.",
        ),
        "fr": (
            "Votre demande n'a pas été approuvée",
            "Un remboursement complet a été lancé. Ouvrez Wassla pour voir les détails.",
        ),
        "ar": (
            "لم تتم الموافقة على طلبك",
            "بدأ استرداد المبلغ كاملًا. افتح Wassla لمعرفة التفاصيل.",
        ),
    },
    ("payment.captured", "pending_approval"): {
        "en": (
            "Payment received",
            "Your request is paid and awaiting staff review. Open Wassla to follow it.",
        ),
        "fr": (
            "Paiement reçu",
            "Votre demande est payée et en attente de l'examen de notre équipe. Ouvrez Wassla pour suivre son état.",
        ),
        "ar": (
            "تم استلام الدفع",
            "تم دفع طلبك وهو بانتظار مراجعة فريقنا. افتح Wassla لمتابعة حالته.",
        ),
    },
}

_VERIFICATION_CHANNELS = frozenset(
    {channels.KYC_STATUS_CHANGED, channels.LEG_PROOF_STATUS_CHANGED}
)

#: Ticket review copy names the mode it is about (L3A): a traveler with a
#: flight and a ferry on one journey must be told which ticket was decided.
_TICKET_PUSH_COPY: dict[tuple[str, str], dict[str, tuple[str, str]]] = {
    ("FLIGHT", "approved"): {
        "en": (
            "Flight ticket approved",
            "Open Wassla to see your verified journey.",
        ),
        "fr": (
            "Billet d'avion approuvé",
            "Ouvrez Wassla pour voir votre trajet vérifié.",
        ),
        "ar": (
            "تمت الموافقة على تذكرة الطيران",
            "افتح Wassla لرؤية رحلتك الموثّقة.",
        ),
    },
    ("FLIGHT", "rejected"): {
        "en": (
            "Flight ticket needs attention",
            "Open Wassla to see the decision.",
        ),
        "fr": (
            "Votre billet d'avion nécessite votre attention",
            "Ouvrez Wassla pour voir la décision.",
        ),
        "ar": (
            "تذكرة الطيران تتطلب إجراءً",
            "افتح Wassla لرؤية القرار.",
        ),
    },
    ("SEA", "approved"): {
        "en": (
            "Ferry ticket approved",
            "Open Wassla to see your verified journey.",
        ),
        "fr": (
            "Billet de ferry approuvé",
            "Ouvrez Wassla pour voir votre trajet vérifié.",
        ),
        "ar": (
            "تمت الموافقة على تذكرة العبّارة",
            "افتح Wassla لرؤية رحلتك الموثّقة.",
        ),
    },
    ("SEA", "rejected"): {
        "en": (
            "Ferry ticket needs attention",
            "Open Wassla to see the decision.",
        ),
        "fr": (
            "Votre billet de ferry nécessite votre attention",
            "Ouvrez Wassla pour voir la décision.",
        ),
        "ar": (
            "تذكرة العبّارة تتطلب إجراءً",
            "افتح Wassla لرؤية القرار.",
        ),
    },
    ("FLIGHT", "resubmission_requested"): {
        "en": (
            "We need a new flight ticket",
            "Open Wassla to see why and upload it again.",
        ),
        "fr": (
            "Nous avons besoin d'un nouveau billet d'avion",
            "Ouvrez Wassla pour voir pourquoi et le renvoyer.",
        ),
        "ar": (
            "نحتاج إلى تذكرة طيران جديدة",
            "افتح Wassla لمعرفة السبب وإعادة رفعها.",
        ),
    },
    ("SEA", "resubmission_requested"): {
        "en": (
            "We need a new ferry ticket",
            "Open Wassla to see why and upload it again.",
        ),
        "fr": (
            "Nous avons besoin d'un nouveau billet de ferry",
            "Ouvrez Wassla pour voir pourquoi et le renvoyer.",
        ),
        "ar": (
            "نحتاج إلى تذكرة عبّارة جديدة",
            "افتح Wassla لمعرفة السبب وإعادة رفعها.",
        ),
    },
}

#: R3. The leg reminder is worded for the mode and the moment it asks about:
#: "Have you boarded?" is not "Have you set off?". No city, time or amount on
#: the lock screen; the app reads those.
_REMINDER_BODY = {
    "en": "Open Wassla to confirm it so senders can follow their parcel. Running late? Tell them the new time.",
    "fr": "Ouvrez Wassla pour confirmer afin que les expéditeurs suivent leur colis. En retard ? Indiquez-leur la nouvelle heure.",
    "ar": "افتح Wassla للتأكيد ليتمكن المُرسِلون من متابعة طرودهم. تأخرت؟ أخبرهم بالموعد الجديد.",
}
_REMINDER_PUSH_COPY: dict[tuple[str, str], dict[str, tuple[str, str]]] = {
    ("departed", "FLIGHT"): {
        "en": ("Have you boarded your flight?", _REMINDER_BODY["en"]),
        "fr": ("Avez-vous embarqué dans votre avion ?", _REMINDER_BODY["fr"]),
        "ar": ("هل صعدت إلى طائرتك؟", _REMINDER_BODY["ar"]),
    },
    ("arrived", "FLIGHT"): {
        "en": ("Have you landed?", _REMINDER_BODY["en"]),
        "fr": ("Avez-vous atterri ?", _REMINDER_BODY["fr"]),
        "ar": ("هل هبطت؟", _REMINDER_BODY["ar"]),
    },
    ("departed", "DRIVE"): {
        "en": ("Have you set off?", _REMINDER_BODY["en"]),
        "fr": ("Êtes-vous parti ?", _REMINDER_BODY["fr"]),
        "ar": ("هل انطلقت؟", _REMINDER_BODY["ar"]),
    },
    ("arrived", "DRIVE"): {
        "en": ("Have you arrived?", _REMINDER_BODY["en"]),
        "fr": ("Êtes-vous arrivé ?", _REMINDER_BODY["fr"]),
        "ar": ("هل وصلت؟", _REMINDER_BODY["ar"]),
    },
    ("departed", "SEA"): {
        "en": ("Has your ferry left?", _REMINDER_BODY["en"]),
        "fr": ("Votre ferry est-il parti ?", _REMINDER_BODY["fr"]),
        "ar": ("هل غادرت العبّارة؟", _REMINDER_BODY["ar"]),
    },
    ("arrived", "SEA"): {
        "en": ("Has your ferry arrived?", _REMINDER_BODY["en"]),
        "fr": ("Votre ferry est-il arrivé ?", _REMINDER_BODY["fr"]),
        "ar": ("هل وصلت العبّارة؟", _REMINDER_BODY["ar"]),
    },
}


class PushBindingSuperseded(Exception):
    """A later operation on the installation was already applied, or the app's
    counter collided with one.

    ``current_sequence`` is the newest number the server has seen, so an app
    whose own counter was lost can catch up instead of being refused forever.
    """

    def __init__(self, current_sequence: int) -> None:
        super().__init__(current_sequence)
        self.current_sequence = current_sequence


class PushSessionEnded(Exception):
    """The sign-in the access token names has ended (or was never issued)."""


Operation = PushInstallationBinding.Operation


def _claim_binding_sequence(
    installation_id: UUID,
    sequence: int,
    *,
    operation: str,
    user_id: int,
    session_id: UUID,
    token_fingerprint: str = "",
) -> bool:
    """Record ``sequence`` as the installation's newest operation.

    Runs inside the caller's transaction and holds the installation's row lock
    until it ends, so operations on one installation are applied in the order
    the app numbered them. Raises :class:`PushBindingSuperseded` when a higher
    number was already applied, or when the same number was already used for
    a different operation, account, sign-in or token. Returns True for an
    exact repeat of the operation already recorded at this number, which the
    caller acknowledges without changing anything. Callers check first, under
    the account lock, that ``session_id`` is live.
    """

    identity = {
        "operation": operation,
        "user_id": user_id,
        "session_id": session_id,
        "token_fingerprint": token_fingerprint,
    }
    binding, created = PushInstallationBinding.objects.select_for_update().get_or_create(
        installation_id=installation_id,
        defaults={"sequence": sequence, **identity},
    )
    if created:
        return False
    if sequence < binding.sequence:
        raise PushBindingSuperseded(binding.sequence)
    if sequence == binding.sequence:
        if any(getattr(binding, field) != value for field, value in identity.items()):
            raise PushBindingSuperseded(binding.sequence)
        return True
    binding.sequence = sequence
    for field, value in identity.items():
        setattr(binding, field, value)
    binding.save()
    return False


def register_push_device(
    *,
    user,
    token: str,
    installation_id: UUID,
    platform: str,
    binding_sequence: int,
    session_id,
    app_version: str = "",
) -> PushDevice:
    """Idempotently bind one installation and one current token to ``user``.

    ``session_id`` is the sign-in that registers (the access token's ``sid``).
    It must be live, which is checked under the account lock that ending a
    sign-in also takes: a registration that ran first is switched off by the
    end, and one that runs after it is refused with :class:`PushSessionEnded`.
    Raises :class:`PushBindingSuperseded` when a later operation on the
    installation was already applied (the app moved on, and this request must
    not rebind the phone to ``user``). An exact repeat of the registration the
    installation last recorded returns the binding as it stands.
    """

    fingerprint = PushDevice.fingerprint(token)
    for attempt in range(2):
        try:
            with transaction.atomic():
                lock_account(user)
                session = SignInSession.live(user_id=user.pk, session_id=session_id)
                if session is None:
                    raise PushSessionEnded
                repeat = _claim_binding_sequence(
                    installation_id,
                    binding_sequence,
                    operation=Operation.REGISTER,
                    user_id=user.pk,
                    session_id=session.pk,
                    token_fingerprint=fingerprint,
                )
                if repeat:
                    current = PushDevice.objects.filter(
                        installation_id=installation_id,
                        user=user,
                        session=session,
                        token_fingerprint=fingerprint,
                        binding_sequence=binding_sequence,
                        active=True,
                    ).first()
                    if current is None:
                        # The binding this number made is gone or switched off
                        # (its token moved to another installation, or Firebase
                        # refused it): the app registers again, numbered after
                        # this one, instead of reading this number as live.
                        raise PushBindingSuperseded(binding_sequence)
                    return current
                rows = list(
                    PushDevice.objects.select_for_update()
                    .filter(
                        Q(installation_id=installation_id)
                        | Q(token_fingerprint=fingerprint)
                    )
                    .order_by("id")
                )
                by_installation = next(
                    (row for row in rows if row.installation_id == installation_id),
                    None,
                )
                by_token = next(
                    (row for row in rows if row.token_fingerprint == fingerprint),
                    None,
                )
                device = by_installation or by_token
                if device is None:
                    device = PushDevice(installation_id=installation_id)
                if by_installation is not None and by_token not in (
                    None,
                    by_installation,
                ):
                    by_token.delete()

                rotated_or_rebound = device.pk is not None and (
                    device.token_fingerprint != fingerprint or device.user_id != user.pk
                )
                device.user = user
                device.provider = PushDevice.Provider.FCM
                device.platform = platform
                device.installation_id = installation_id
                device.token = token
                device.token_fingerprint = fingerprint
                device.app_version = app_version
                device.session = session
                device.binding_sequence = binding_sequence
                device.active = True
                device.last_seen_at = timezone.now()
                if rotated_or_rebound:
                    device.last_success_at = None
                    device.last_failure_at = None
                device.save()
                return device
        except IntegrityError:
            if attempt:
                raise
    raise RuntimeError("Push device registration retry was exhausted.")


def _switch_off(devices) -> int:
    now = timezone.now()
    return devices.filter(active=True).update(
        active=False, last_seen_at=now, updated_at=now
    )


def deactivate_session_push_devices(session) -> int:
    """Switch off every device the sign-in ``session`` registered.

    Called by `apps.accounts.sessions.end_session` under the account lock, in
    the transaction that ends the sign-in. The installation's order is left
    alone: a registration of the ended sign-in is refused because the sign-in
    ended, and another sign-in's binding on the same phone stays on.
    """

    return _switch_off(PushDevice.objects.filter(session=session))


def unregister_push_device(
    *,
    user,
    installation_id: UUID,
    session_id,
    binding_sequence: int | None = None,
) -> bool:
    """Switch off this installation's device if ``session_id`` registered it.

    Owner-scoped and idempotent, and the sign-in itself stays live: this is the
    phone turning its own push off. A device another sign-in registered since
    is left alone, and an ended sign-in changes nothing, not even the
    installation's order. With ``binding_sequence`` the operation takes its
    place in that order: one numbered below an operation already applied
    raises :class:`PushBindingSuperseded` and leaves the newer registration
    on. (A sign-out is different: it ends the sign-in, so it switches its
    devices off however late it arrives; see `deactivate_session_push_devices`.)
    """

    with transaction.atomic():
        lock_account(user)
        session = SignInSession.live(user_id=user.pk, session_id=session_id)
        if session is None:
            return False
        if binding_sequence is not None:
            _claim_binding_sequence(
                installation_id,
                binding_sequence,
                operation=Operation.UNREGISTER,
                user_id=user.pk,
                session_id=session.pk,
            )
        return bool(
            _switch_off(
                PushDevice.objects.filter(
                    user=user, installation_id=installation_id, session=session
                )
            )
        )


def deactivate_all_push_devices(*, user) -> int:
    """Switch off every active installation of ``user`` (L18A, ending sessions).

    Used when the account changes hands: a device left on would keep delivering
    the owner's notifications to a phone that is no longer theirs. The caller
    ends every sign-in in the same transaction, so no token issued before can
    register a phone again; the app registers on its next sign-in.
    """

    return _switch_off(PushDevice.objects.filter(user=user))


def _preference_allows(
    user_id: int, category: str, preferences: dict[int, NotificationPreference]
) -> bool:
    preference = preferences.get(user_id)
    if category == "messages":
        return preference is None or preference.messages_enabled
    if category == "marketplace":
        return preference is None or preference.marketplace_enabled
    return True


def _safe_data(
    *, channel: str, event_id: str, notification_id: int | None, payload: dict[str, Any]
) -> dict[str, str]:
    data = {"channel": channel, "event_id": event_id}
    if notification_id is not None:
        data["notification_id"] = str(notification_id)
    for key in _SAFE_DATA_FIELDS:
        value = payload.get(key)
        if value is not None and key != "notification_id":
            rendered = str(value)
            if len(rendered) <= 128:
                data[key] = rendered
    return data


def enqueue_fcm_for_event(
    *,
    channel: str,
    event_id: str,
    payload: dict[str, Any],
    targets: list[int],
) -> int:
    """XADD localized per-user multicast payloads; return entry count."""

    if not bool(getattr(settings, "FCM_ENABLED", False)):
        return 0
    spec = _PUSH_SPECS.get(channel)
    if spec is None or not targets:
        return 0

    devices = list(
        PushDevice.objects.filter(user_id__in=targets, active=True)
        .select_related("user")
        .order_by("user_id", "id")
    )
    if not devices:
        return 0
    preferences = {
        row.user_id: row
        for row in NotificationPreference.objects.filter(user_id__in=targets)
    }
    notification_ids = dict(
        Notification.objects.filter(
            event_id=event_id, recipient_id__in=targets
        ).values_list("recipient_id", "id")
    )
    by_user: dict[int, list[PushDevice]] = defaultdict(list)
    for device in devices:
        by_user[device.user_id].append(device)

    category, android_channel, collapse_key, localized = spec
    status = str(payload.get("status", "")).strip().lower()
    if channel in _VERIFICATION_CHANNELS:
        # A verification decision is worded by its outcome: "ask for more"
        # stores the rejected status but must not read as a rejection (L6A).
        status = str(payload.get("outcome") or status).strip().lower()
    elif channel == channels.PAYMENT_CAPTURED:
        # Awaiting-review wording follows the request, not the payment event.
        status = str(payload.get("request_status", "")).strip().lower()
    localized = _STATUS_PUSH_COPY.get((channel, status), localized)
    if channel == channels.LEG_PROOF_STATUS_CHANGED:
        mode = str(payload.get("mode", "")).strip().upper()
        localized = _TICKET_PUSH_COPY.get((mode, status), localized)
    if channel == channels.JOURNEY_LEG_REMINDER:
        progress_kind = str(payload.get("progress_kind", "")).strip().lower()
        mode = str(payload.get("mode", "")).strip().upper()
        localized = _REMINDER_PUSH_COPY.get((progress_kind, mode), localized)
    if (
        channel == channels.CHAT_MESSAGE_NEW
        and payload.get("has_photo")
        and not payload.get("body")
    ):
        localized = _CHAT_PHOTO_PUSH_COPY
    pending_entries: list[dict[str, str]] = []
    for user_id, user_devices in by_user.items():
        if not _preference_allows(user_id, category, preferences):
            continue
        language = normalize_communication_language(
            user_devices[0].user.preferred_language
        )
        title, body = localized.get(language, localized["en"])
        notification_id = notification_ids.get(user_id)
        data = _safe_data(
            channel=channel,
            event_id=event_id,
            notification_id=notification_id,
            payload=payload,
        )
        if (
            channel == channels.JOURNEY_LEG_REMINDER
            and notification_id is not None
            # Only a step the app draws with buttons carries a tag: the app
            # replaces the system-drawn notification with its own buttoned one.
            and (progress_kind, mode) in _REMINDER_PUSH_COPY
        ):
            # One stream entry per phone: each carries its own signed answer
            # token, which names that notification and that device. The token
            # exists only here, never in the stored inbox payload.
            from apps.trips.reminder_answers import mint_answer_token

            android_tag = f"wassla.reminder.{notification_id}"
            batches = [
                (
                    [device],
                    {
                        **data,
                        "answer_token": mint_answer_token(
                            notification_id=notification_id, device_id=device.pk
                        ),
                        "title": title,
                        "body": body,
                        "language": language,
                        "notification_tag": android_tag,
                    },
                )
                for device in user_devices
            ]
            # iOS registers one action-button set per category, so the entry
            # names the one this reminder's mode and step use.
            apns_category = f"wassla.reminder.{mode}.{progress_kind}"
        else:
            batches = [
                (user_devices[offset : offset + _FCM_MAX_TOKENS], data)
                for offset in range(0, len(user_devices), _FCM_MAX_TOKENS)
            ]
            android_tag = None
            apns_category = None
        for batch, batch_data in batches:
            fcm_payload = {
                "event_id": event_id,
                "user_id": user_id,
                "tokens": [device.token for device in batch],
                "device_ids": [device.pk for device in batch],
                "token_fingerprints": [
                    device.token_fingerprint for device in batch
                ],
                # The worker sends to a device only while the sign-in that
                # registered it is still the one bound to it (N1, N-F).
                "session_ids": [str(device.session_id) for device in batch],
                "title": title,
                "body": body,
                "android_channel_id": android_channel,
                "collapse_key": collapse_key,
                "data": batch_data,
                **({"android_tag": android_tag} if android_tag else {}),
                **({"apns_category": apns_category} if apns_category else {}),
            }
            pending_entries.append(
                {
                    "event_id": event_id,
                    "user_id": str(user_id),
                    "payload": json.dumps(fcm_payload, separators=(",", ":")),
                }
            )
    if not pending_entries:
        return 0

    from apps.core.redis_bus import get_client

    # One network round trip for a fanout. Notification rows remain the durable
    # per-recipient audit; batching changes only transport enqueue mechanics.
    pipeline = get_client().pipeline(transaction=False)
    for fields in pending_entries:
        pipeline.xadd(
            settings.FCM_STREAM,
            fields,
            maxlen=_STREAM_MAXLEN,
            approximate=True,
        )
    pipeline.execute()
    return len(pending_entries)


def consume_fcm_results(*, limit: int = 100) -> int:
    """Apply Go sender feedback without ever moving raw tokens across logs."""

    if limit <= 0 or limit > 500:
        raise ValueError("FCM feedback limit must be between 1 and 500.")
    if not bool(getattr(settings, "FCM_ENABLED", False)):
        return 0
    client = None
    try:
        from apps.core.redis_bus import get_client

        client = get_client()
        try:
            client.xgroup_create(
                settings.FCM_RESULTS_STREAM,
                settings.FCM_RESULTS_CONSUMER_GROUP,
                id="0",
                mkstream=True,
            )
        except redis.ResponseError as exc:
            if "BUSYGROUP" not in str(exc):
                raise
        # Drain this stable consumer's pending entries before reading new ones.
        # If Django stopped after applying a result but before XACK, replay is
        # harmless because both timestamp updates are idempotent.
        messages = client.xreadgroup(
            settings.FCM_RESULTS_CONSUMER_GROUP,
            settings.FCM_RESULTS_CONSUMER_NAME,
            {settings.FCM_RESULTS_STREAM: "0"},
            count=limit,
            block=None,
        )
        if not any(entries for _stream, entries in messages):
            messages = client.xreadgroup(
                settings.FCM_RESULTS_CONSUMER_GROUP,
                settings.FCM_RESULTS_CONSUMER_NAME,
                {settings.FCM_RESULTS_STREAM: ">"},
                count=limit,
                block=None,
            )
    except redis.RedisError:
        logger.warning("push feedback stream unavailable")
        return 0

    processed = 0
    for _stream, entries in messages:
        for entry_id, fields in entries:
            try:
                raw = fields.get("payload", "")
                result = json.loads(raw)
                successful = _validated_device_results(result, "successful")
                invalid = _validated_device_results(result, "invalid")
                now = timezone.now()
                with transaction.atomic():
                    if successful:
                        PushDevice.objects.filter(
                            _device_result_query(successful), active=True
                        ).update(
                            last_success_at=now,
                            last_failure_at=None,
                            updated_at=now,
                        )
                    if invalid:
                        PushDevice.objects.filter(
                            _device_result_query(invalid)
                        ).update(
                            active=False,
                            last_failure_at=now,
                            updated_at=now,
                        )
                client.xack(
                    settings.FCM_RESULTS_STREAM,
                    settings.FCM_RESULTS_CONSUMER_GROUP,
                    entry_id,
                )
                processed += 1
            except (TypeError, ValueError, json.JSONDecodeError):
                logger.warning("dropping malformed push feedback entry id=%s", entry_id)
                client.xack(
                    settings.FCM_RESULTS_STREAM,
                    settings.FCM_RESULTS_CONSUMER_GROUP,
                    entry_id,
                )
            except Exception:
                logger.exception("push feedback application failed id=%s", entry_id)
    return processed


def _validated_device_ids(value: Any) -> list[int]:
    if value is None:
        return []
    if not isinstance(value, list) or len(value) > _FCM_MAX_TOKENS:
        raise ValueError("invalid device id list")
    ids = []
    for item in value:
        if isinstance(item, bool):
            raise ValueError("invalid device id")
        device_id = int(item)
        if device_id <= 0:
            raise ValueError("invalid device id")
        ids.append(device_id)
    return ids


def _validated_device_results(
    result: dict[str, Any], outcome: str
) -> list[tuple[int, str]]:
    ids = _validated_device_ids(result.get(f"{outcome}_device_ids"))
    fingerprints = result.get(f"{outcome}_token_fingerprints")
    if not ids and fingerprints is None:
        return []
    if not isinstance(fingerprints, list) or len(fingerprints) != len(ids):
        raise ValueError("device feedback fingerprints must align with ids")
    validated = []
    for fingerprint in fingerprints:
        if not isinstance(fingerprint, str) or len(fingerprint) != 64:
            raise ValueError("invalid token fingerprint")
        normalized = fingerprint.lower()
        if any(character not in "0123456789abcdef" for character in normalized):
            raise ValueError("invalid token fingerprint")
        validated.append(normalized)
    return list(zip(ids, validated, strict=True))


def _device_result_query(devices: list[tuple[int, str]]) -> Q:
    query = Q()
    for device_id, fingerprint in devices:
        query |= Q(id=device_id, token_fingerprint=fingerprint)
    return query


def deactivate_stale_push_devices(*, days: int = 180) -> int:
    """Disable installations not seen for a bounded operator-selected age."""

    if days < 30:
        raise ValueError("Stale-device threshold must be at least 30 days.")
    cutoff = timezone.now() - timedelta(days=days)
    return PushDevice.objects.filter(active=True, last_seen_at__lt=cutoff).update(
        active=False,
        updated_at=timezone.now(),
    )
