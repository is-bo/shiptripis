"""Read-only view of the sender and traveler's chat during an active dispute (SC).

Only Trust / Verification and Super Admin (`view_disputes` AND `view_evidence`)
may open a conversation, never on their own case, and only while the dispute is
in `Dispute.ACTIVE_STATUSES`. Both members are told (`staff_can_read` on chat
eligibility). Every page load and every photo opened writes an audit row with
no message text or storage reference.
"""

from __future__ import annotations

from django.core.exceptions import PermissionDenied
from django.http import Http404, HttpResponse, HttpResponseBadRequest, HttpResponseRedirect
from django.shortcuts import get_object_or_404
from django.urls import reverse
from django.utils import timezone
from django.views.decorators.http import require_GET

from apps.chat.models import ChatMessage
from apps.core.stored_photos import PhotoStorageUnavailable, is_expired, staff_url
from apps.disputes.models import Dispute
from apps.parcels import tracking
from apps.parcels.projection import parcel_title

from .console_presenters import request_route_nodes
from .console_records import item, record_item
from .people_links import display_name, support_links, support_url
from .permissions import has_all_admin_permissions, refuse_own_subject, staff_member_required
from .services import record_admin_action
from .utils import parse_positive_id

PAGE_SIZE = 100
AUDIT_ACTION = "dispute.chat_viewed"
AUDIT_REASON = "Review the conversation during a dispute"


def _load_active_dispute(request, pk: int) -> Dispute:
    if not has_all_admin_permissions(request.user, "view_disputes", "view_evidence"):
        raise PermissionDenied("Your staff role cannot read dispute conversations.")
    dispute = get_object_or_404(
        Dispute.objects.select_related(
            "deal__delivery_request", "deal__sender", "deal__traveler"
        ),
        pk=pk,
        status__in=Dispute.ACTIVE_STATUSES,
    )
    refuse_own_subject(request.user.pk, dispute.deal.sender_id, dispute.deal.traveler_id)
    return dispute


@require_GET
@staff_member_required
def dispute_chat(request, pk: int):
    from .console_views import _render

    dispute = _load_active_dispute(request, pk)
    deal = dispute.deal
    before_raw = request.GET.get("before", "")
    before_id = None
    if before_raw:
        before_id = parse_positive_id(before_raw)
        if before_id is None:
            return HttpResponseBadRequest("Invalid page cursor.")

    queryset = ChatMessage.objects.filter(match_id=deal.match_id).select_related("sender")
    if before_id is not None:
        queryset = queryset.filter(id__lt=before_id)
    rows = list(queryset.order_by("-id")[: PAGE_SIZE + 1])
    has_more = len(rows) > PAGE_SIZE
    page_messages = list(reversed(rows[:PAGE_SIZE]))

    messages_list = [
        {
            "id": msg.pk,
            "at": msg.created_at,
            "author": display_name(msg.sender),
            "side": "sender" if msg.sender_id == deal.sender_id else "traveler",
            "body": msg.body,
            "photo_url": (
                reverse("admin_console:dispute-chat-photo", args=(dispute.pk, msg.pk))
                if msg.photo_key
                else ""
            ),
            "photo_expired": is_expired(msg),
            "removed": msg.removed_at is not None,
        }
        for msg in page_messages
    ]
    older_url = (
        f"{reverse('admin_console:dispute-chat', args=(dispute.pk,))}?before={page_messages[0].pk}"
        if has_more and page_messages
        else ""
    )
    tracking_number = tracking.for_deal(deal)
    metadata = {"match_id": deal.match_id, "message_count": len(page_messages)}
    if before_id is not None:
        metadata["before_id"] = before_id
    record_admin_action(
        actor=request.user,
        action=AUDIT_ACTION,
        reason=AUDIT_REASON,
        target=dispute,
        reference=tracking_number,
        metadata=metadata,
    )
    return _render(
        request,
        "admin/console/dispute_chat.html",
        {
            "title": f"Conversation · {tracking_number}",
            "dispute": {
                "id": dispute.pk,
                "tracking_number": tracking_number,
                "title": parcel_title(deal.delivery_request),
                "url": reverse("admin_console:dispute-detail", args=(dispute.pk,)),
            },
            "sender": {
                "id": deal.sender_id,
                "name": display_name(deal.sender),
                "support_url": support_url(request.user, deal.sender, deal_id=deal.pk),
            },
            "traveler": {
                "id": deal.traveler_id,
                "name": display_name(deal.traveler),
                "support_url": support_url(request.user, deal.traveler, deal_id=deal.pk),
            },
            "messages_list": messages_list,
            "older_url": older_url,
            "opened_at": timezone.now(),
            "viewer": display_name(request.user),
            "sender_user": deal.sender,
            "traveler_user": deal.traveler,
            "route_nodes": request_route_nodes(deal.delivery_request),
            "support_links": support_links(request.user, deal),
            "linked": [
                item(
                    "scales", "Dispute",
                    f"{dispute.get_category_display()}, {dispute.get_status_display().lower()}",
                    reverse("admin_console:dispute-detail", args=(dispute.pk,)),
                ),
                record_item(
                    request, "view_deals", "box", "Delivery",
                    deal.get_status_display(), "deal-detail", deal.pk,
                ),
            ],
        },
    )


@require_GET
@staff_member_required
def dispute_chat_photo(request, pk: int, message_id: int):
    dispute = _load_active_dispute(request, pk)
    target = get_object_or_404(
        ChatMessage, pk=message_id, match_id=dispute.deal.match_id
    )
    if not target.photo_key:
        raise Http404
    try:
        url = staff_url(target)
    except PhotoStorageUnavailable as exc:
        return HttpResponse(str(exc), status=503)
    record_admin_action(
        actor=request.user,
        action=AUDIT_ACTION,
        reason=AUDIT_REASON,
        target=dispute,
        reference=tracking.for_deal(dispute.deal),
        metadata={"match_id": dispute.deal.match_id, "message_id": target.pk, "photo": True},
    )
    response = HttpResponseRedirect(url)
    response["Cache-Control"] = "no-store"
    response["Referrer-Policy"] = "no-referrer"
    return response
