"""Sea crossings in the Geography console (L3B).

A crossing is one direction of a ferry line between two catalogue cities. The
rules live in `apps.locations.sea_crossings`: a reason for every change, one
audit row per change, permission `manage_settings`. These views only collect
the reason and show the result, so the page and the domain command cannot
disagree about who may act or what a change does.
"""

from __future__ import annotations

from django import forms
from django.contrib import messages
from django.http import Http404
from django.shortcuts import get_object_or_404, redirect
from django.urls import reverse

from apps.core.business_settings import NoActiveBusinessSettings
from apps.core.marketplace_policy import InvalidMarketplacePolicy, marketplace_policy
from apps.locations.models import Country, SeaCrossing
from apps.locations.sea_crossings import (
    MANAGE_CROSSINGS_PERMISSION,
    SeaCrossingError,
    activate_crossing,
    create_crossing,
    deactivate_crossing,
    resolve_port,
)

from .console_forms import ConsoleForm
from .permissions import has_admin_permission

BACK_URL_NAME = "admin_console:geography"
ANCHOR = "#st-sea-crossings"

#: Refusals that belong to a field of the add form rather than to the page.
_FIELD_FOR_CODE = {
    "sea_crossing_ports_identical": "destination_city",
    # Form-level errors: they concern the pair, not one field.
    "sea_crossing_coordinates_missing": None,
    "sea_crossing_exists": None,
}


def may_manage_crossings(user) -> bool:
    return has_admin_permission(user, MANAGE_CROSSINGS_PERMISSION)


def sea_switch_state() -> bool | None:
    """The "Sea legs" switch, or None when the settings cannot be read."""

    try:
        return marketplace_policy().sea_legs_enabled
    except (NoActiveBusinessSettings, InvalidMarketplacePolicy):
        return None


def crossing_lines(user) -> list[dict]:
    """One entry per ferry line: the way that starts outside Algeria, then back."""

    may_manage = may_manage_crossings(user)
    crossings = SeaCrossing.objects.select_related(
        "origin_locality__country", "destination_locality__country"
    ).order_by("origin_locality__name", "destination_locality__name", "pk")
    lines: dict[frozenset, dict] = {}
    for crossing in sorted(crossings, key=lambda c: c.origin_locality.country_id == "DZ"):
        origin, destination = crossing.origin_locality, crossing.destination_locality
        line = lines.setdefault(
            frozenset((origin.pk, destination.pk)),
            {
                "nodes": [
                    {"name": origin.name, "country": origin.country_id},
                    {"name": destination.name, "country": destination.country_id, "mode": "SEA"},
                ],
                "start": origin.pk,
                "kilometres": round(crossing.distance_meters / 1000),
                "this_way": None,
                "way_back": None,
                "is_on": False,
            },
        )
        action = "deactivate" if crossing.is_active else "activate"
        line["this_way" if origin.pk == line["start"] else "way_back"] = {
            "is_on": crossing.is_active,
            "name": f"{origin.name} to {destination.name}",
            "url": reverse("admin_console:sea-crossing-toggle", args=(crossing.pk, action))
            if may_manage
            else "",
        }
        line["is_on"] = line["is_on"] or crossing.is_active
    return list(lines.values())


class SeaCrossingForm(ConsoleForm):
    origin_country = forms.ModelChoiceField(
        queryset=Country.objects.order_by("name"),
        label="From, country",
        empty_label=None,
    )
    origin_city = forms.CharField(
        max_length=200,
        label="From, city",
        help_text="The catalogue name, for example Marseille.",
    )
    destination_country = forms.ModelChoiceField(
        queryset=Country.objects.order_by("name"),
        label="To, country",
        empty_label=None,
    )
    destination_city = forms.CharField(
        max_length=200,
        label="To, city",
        help_text="The catalogue name, for example Algiers.",
    )
    start_active = forms.BooleanField(
        required=False,
        label="Turn it on straight away",
        help_text="Without this it is saved switched off.",
    )
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Saved in the audit log.",
    )

    origin = None
    destination = None

    def clean(self):
        cleaned = super().clean()
        for side in ("origin", "destination"):
            country = cleaned.get(f"{side}_country")
            city = cleaned.get(f"{side}_city")
            if country is None or not city:
                continue
            place, why = resolve_port(country.code, city)
            if place is None:
                self.add_error(f"{side}_city", f"This city cannot be used: {why}.")
            setattr(self, side, place)
        return cleaned


class CrossingReasonForm(ConsoleForm):
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Saved in the audit log.",
    )


def crossing_line(crossing: SeaCrossing) -> str:
    origin, destination = crossing.origin_locality, crossing.destination_locality
    return (
        f"{origin.name}, {origin.country_id} → {destination.name}, "
        f"{destination.country_id}"
    )


def sea_crossing_new(request):
    from .console_views import _geography_page, _operation_error

    form = SeaCrossingForm(request.POST or None, auto_id="sea_%s")
    back = reverse(BACK_URL_NAME) + ANCHOR
    if request.method == "POST" and form.is_valid():
        data = form.cleaned_data
        try:
            crossing = create_crossing(
                actor=request.user,
                origin_locality_id=form.origin.pk,
                destination_locality_id=form.destination.pk,
                reason=data["reason"],
                active=data["start_active"],
            )
        except SeaCrossingError as exc:
            if exc.code in _FIELD_FOR_CODE:
                form.add_error(_FIELD_FOR_CODE[exc.code], exc.message)
            else:
                _operation_error(request, "Adding the sea crossing", exc)
        else:
            messages.success(
                request,
                f"{crossing_line(crossing)} was added"
                f"{' and is on' if crossing.is_active else ', switched off'}.",
            )
            return redirect(back)
    return _geography_page(request, add_form=form)


def sea_crossing_toggle(request, pk: int, action: str):
    from .console_views import _geography_page, _operation_error

    if action not in ("activate", "deactivate"):
        raise Http404
    crossing = get_object_or_404(
        SeaCrossing.objects.select_related(
            "origin_locality__country", "destination_locality__country"
        ),
        pk=pk,
    )
    turning_on = action == "activate"
    form = CrossingReasonForm(request.POST or None, auto_id="ask_%s")
    back = reverse(BACK_URL_NAME) + ANCHOR
    line = crossing_line(crossing)
    if request.method == "POST" and form.is_valid():
        change = activate_crossing if turning_on else deactivate_crossing
        try:
            change(
                actor=request.user,
                crossing_id=crossing.pk,
                reason=form.cleaned_data["reason"],
            )
        except SeaCrossingError as exc:
            _operation_error(request, "Changing the sea crossing", exc)
        else:
            messages.success(request, f"{line} is now {'on' if turning_on else 'off'}.")
            return redirect(back)
    verb = "Turn on" if turning_on else "Turn off"
    ask = {
        "title": f"{verb} {crossing.origin_locality.name} to "
        f"{crossing.destination_locality.name}?",
        "text": (
            "Travelers can use this line for sea legs again, from the next request."
            if turning_on
            else "From the next request, no new sea leg and no new request to carry on trips "
            "that use this line. Funded deliveries are never touched."
        ),
        "form": form,
        "submit": verb,
        "danger": not turning_on,
        "cancel_url": back,
    }
    return _geography_page(request, ask=ask)
