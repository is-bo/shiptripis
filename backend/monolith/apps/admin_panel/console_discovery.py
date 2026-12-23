"""The person page's "Public profile" tab, and hiding a public profile (L2A).

Read only, except one audited action: staff may hide a member's public profile
with a reason, and show it again (spec 4.5). Hiding never edits what the
member chose; it overrides it until it is lifted, and the member sees only
that the profile is "not currently visible".
"""

from __future__ import annotations

from django import forms
from django.contrib import messages
from django.contrib.auth import get_user_model
from django.db.models import Q
from django.shortcuts import get_object_or_404, redirect
from django.urls import reverse

from apps.discovery.errors import DiscoveryError
from apps.discovery.models import PublicProfile, RouteAlert, TravelerInterest
from apps.discovery.profiles import set_profile_hidden
from apps.parcels import tracking
from apps.parcels.projection import parcel_title

from .console_forms import ConsoleForm
from .console_photos import PhotoRemovalForm
from .console_presenters import datetime_cell, lead_cell, route_cell, status_cell, text_cell
from .people_links import display_name, person_href

User = get_user_model()

DISCOVERY_VIEWS = (("alerts", "Route alerts"), ("interests", "“I can carry this”"))


class ProfileVisibilityForm(ConsoleForm):
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Recorded in the audit log. The member is not shown it.",
    )


def _city(place) -> str:
    return place.official_label if place is not None else "—"


def _stop(place) -> dict:
    return {"name": _city(place), "country": getattr(place, "country_id", None) or ""}


def _profile_summary(person) -> dict:
    profile = (
        PublicProfile.objects.select_related("hidden_by")
        .prefetch_related(
            "usual_routes__origin_locality__parent",
            "usual_routes__destination_locality__parent",
        )
        .filter(user=person)
        .first()
    )
    if profile is None:
        state = ("Never set up", "", "off")
    elif profile.hidden_at is not None:
        state = ("Hidden by staff", "bad", "eye-off")
    elif profile.is_discoverable:
        state = ("Visible", "ok", "eye")
    else:
        state = ("Turned off by the member", "", "off")
    hidden = profile is not None and profile.hidden_at is not None
    return {
        "state": {"label": state[0], "tone": state[1], "icon": state[2]},
        "consented_at": profile.consented_at if profile else None,
        "consent_version": profile.consent_version if profile else "",
        "routes": [
            [_stop(route.origin_locality), _stop(route.destination_locality)]
            for route in (profile.usual_routes.all() if profile else ())
        ],
        "hidden": (
            {
                "at": profile.hidden_at,
                "by": profile.hidden_by.email if profile.hidden_by else "—",
                "reason": profile.hidden_reason,
            }
            if hidden
            else None
        ),
    }


def _visibility(person, source, form) -> dict:
    """The one audited action on a profile, as the panel beside it."""

    hidden = PublicProfile.objects.filter(user=person, hidden_at__isnull=False).exists()
    query = f"?from={source}" if source else ""
    return {
        "hidden": hidden,
        "url": reverse("admin_console:user-profile-visibility", args=(person.pk,)) + query,
        "form": form or ProfileVisibilityForm(auto_id="id_profile_%s"),
    }


def build_discovery(request, person, caps, header, source, *, forms, sections, page, list_):
    """The profile and what it did, for staff who read members; the actions for who may act."""

    def alerts(request, person, caps, source, size):
        queryset = (
            RouteAlert.objects.filter(user=person)
            .select_related(
                "origin_locality__parent", "destination_locality__parent", "subject_user"
            )
            .order_by("-created_at", "-pk")
        )
        page_obj = page(request, queryset, size)
        rows = []
        for alert in page_obj.object_list:
            other = alert.subject_user
            trips = alert.watches == RouteAlert.Watches.TRIPS
            rows.append({
                "cells": (
                    lead_cell(
                        alert.get_watches_display(),
                        f"From {display_name(other)}, {other.email}" if other else "From anyone",
                        href=person_href(other.pk) if other else "",
                        icon="trip" if trips else "box",
                    ),
                    route_cell([_stop(alert.origin_locality), _stop(alert.destination_locality)]),
                    datetime_cell(alert.created_at),
                    status_cell("active" if alert.is_active else "cancelled",
                                "On" if alert.is_active else "Deleted by the member"),
                )
            })
        return list_(
            ("Watches", "Route", "Since", "State"), rows, page_obj=page_obj,
            empty="This person has no route alerts.",
            note="What this person asked to be told about.",
        )

    def interests(request, person, caps, source, size):
        queryset = (
            TravelerInterest.objects.filter(
                Q(traveler=person) | Q(delivery_request__sender=person)
            )
            .select_related("traveler", "delivery_request__sender")
            .order_by("-created_at", "-pk")
        )
        page_obj = page(request, queryset, size)
        rows = []
        for interest in page_obj.object_list:
            sent = interest.traveler_id == person.pk
            other = interest.delivery_request.sender if sent else interest.traveler
            rows.append({
                "cells": (
                    lead_cell(
                        f"{'Sent to' if sent else 'Received from'} {display_name(other)}",
                        other.email, href=person_href(other.pk), person=other,
                    ),
                    text_cell(
                        parcel_title(interest.delivery_request) or "Parcel",
                        tracking.for_request(interest.delivery_request),
                    ),
                    text_cell(
                        f"Trip {interest.journey_id}",
                        href=reverse("admin_console:journey-detail", args=(interest.journey_id,))
                        if caps("view_journeys") else "",
                    ),
                    datetime_cell(interest.created_at),
                )
            })
        return list_(
            ("Direction", "Parcel", "Trip", "When"), rows, page_obj=page_obj,
            empty="No “I can carry this” signals involve this person.",
            note="A signal only. It is not an offer and keeps no room on the trip.",
        )

    body = {"profile": None, "sections": [], "views": []}
    if caps("view_users"):
        body = sections(
            request, person, "discovery", DISCOVERY_VIEWS,
            {"alerts": alerts, "interests": interests}, caps, source,
        )
        body["profile"] = _profile_summary(person)
    photo = header["photo"]
    body["photo_form"] = None
    if photo.get("remove_url"):
        body["photo_form"] = forms.get("photo") or PhotoRemovalForm(
            initial={"version": photo["version"]}, auto_id="id_photo_%s"
        )
    # The remove address was opened and there is nothing to remove.
    body["no_photo"] = "photo" in forms and photo["state"] != "active"
    body["visibility"] = (
        _visibility(person, source, forms.get("profile")) if caps("manage_users") else None
    )
    return body


def profile_visibility(request, pk: int):
    """Hide a public profile, or show it again. `manage_users`, audited."""

    from .console_people import person_page
    from .console_views import _operation_error

    person = get_object_or_404(User, pk=pk)
    profile = PublicProfile.objects.filter(user=person).first()
    hiding = profile is None or profile.hidden_at is None
    form = ProfileVisibilityForm(request.POST or None, auto_id="id_profile_%s")
    back = reverse("admin_console:user-detail", args=(person.pk,)) + "?tab=discovery"
    if request.method == "POST" and form.is_valid():
        try:
            set_profile_hidden(
                user=person,
                actor=request.user,
                hidden=hiding,
                reason=form.cleaned_data["reason"],
            )
            messages.success(
                request,
                "The public profile is hidden." if hiding else "The public profile can be seen again.",
            )
            return redirect(back)
        except DiscoveryError as exc:
            _operation_error(request, "Public profile visibility", exc)
    return person_page(request, person, tab="discovery", forms={"profile": form})
