"""Pausing and resuming a journey from the console (L3B).

A staff pause takes a journey out of discovery and refuses new offers on it
until staff lift it (spec 5.7); the traveler cannot lift it and is told only to
contact support. The reason is internal: it is recorded here and in the audit
log and never reaches the member. The rules (who may, which statuses, the
audit row) live in `apps.trips.services`; these views only collect the reason.
"""

from __future__ import annotations

from django import forms
from django.contrib import messages
from django.shortcuts import get_object_or_404, redirect
from django.urls import reverse

from apps.trips.models import Journey
from apps.trips.services import (
    STAFF_PAUSABLE_JOURNEY_STATUSES,
    JourneyDomainError,
    pause_journey,
    resume_journey,
)

from .console_forms import ConsoleForm
from .console_trips import said
from .permissions import has_admin_permission, refuse_own_subject


class JourneyPauseForm(ConsoleForm):
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text=(
            "Recorded in the audit log and kept internal: the traveler is told "
            "only to contact support."
        ),
    )


def pause_state(journey: Journey, *, may_manage: bool) -> dict:
    """What the journey page shows about a pause, and which action it offers."""

    if journey.paused_at is None:
        state = "running"
    elif journey.paused_by_staff:
        state = "staff"
    else:
        state = "owner"
    action = None
    if may_manage:
        if state == "staff":
            action = {"name": "resume", "label": "Resume this trip"}
        elif journey.status in STAFF_PAUSABLE_JOURNEY_STATUSES:
            action = {
                "name": "pause",
                "label": "Take over the pause" if state == "owner" else "Pause this trip",
            }
    return {
        "state": state,
        "since": said(journey.paused_at) if journey.paused_at else "",
        "reason": journey.pause_reason if state == "staff" else "",
        "action": action,
    }


def journey_pause_action(request, pk: int, action: str):
    """`manage_journeys` only; the guard is on the URL, the domain re-checks it."""

    from django.core.exceptions import PermissionDenied
    from django.http import Http404

    from .console_views import _journey_page, _operation_error

    if action not in ("pause", "resume"):
        raise Http404
    # The question is asked over the trip's page, which is `view_journeys` to read.
    if not has_admin_permission(request.user, "view_journeys"):
        raise PermissionDenied
    journey = get_object_or_404(Journey, pk=pk)
    refuse_own_subject(request.user.pk, journey.traveler_id)
    pausing = action == "pause"
    form = JourneyPauseForm(request.POST or None)
    back = reverse("admin_console:journey-detail", args=(journey.pk,))
    if request.method == "POST" and form.is_valid():
        change = pause_journey if pausing else resume_journey
        try:
            change(
                actor=request.user,
                journey_id=journey.pk,
                reason=form.cleaned_data["reason"],
            )
        except JourneyDomainError as exc:
            _operation_error(request, "Changing the trip pause", exc)
        else:
            messages.success(
                request,
                "The trip is paused and is out of discovery."
                if pausing
                else "The trip is no longer paused.",
            )
            return redirect(back)
    ask = {
        "title": f"{'Pause' if pausing else 'Resume'} trip {journey.pk}?",
        "text": (
            "It leaves search and cannot receive new requests to carry. Requests already "
            "waiting cannot be accepted until it is resumed. Paid deliveries are not affected."
            if pausing
            else "It can appear in search and receive requests to carry again."
        ),
        "form": form,
        "submit": "Pause the trip" if pausing else "Resume the trip",
        "danger": pausing,
        "cancel_url": back,
    }
    return _journey_page(request, journey.pk, tab="itinerary", ask=ask)
