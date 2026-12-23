"""Banning a member's account, or restoring it, from the person page (plan L16).

One audited action with a required reason, `manage_users` only (Super Admin).
The rule lives in `staff_actions.set_account_ban`: staff accounts are changed
on Staff & access and nobody bans their own account. A ban signs the person
out; it does not cancel deliveries, move money or release a payout.
"""

from __future__ import annotations

from django import forms
from django.contrib import messages
from django.contrib.auth import get_user_model
from django.shortcuts import get_object_or_404, redirect
from django.urls import reverse
from django.views.decorators.http import require_POST

from apps.accounts.deletion import blockers_for
from apps.core.models import RetentionHold

from . import staff_actions

from .console_forms import ConsoleForm
from .people_links import display_name
from .permissions import has_admin_permission
from .staff_actions import BAN_PERMISSION, StaffActionError, ban_refusal, set_account_ban

User = get_user_model()


#: What stands in the way of deleting an account, as staff read it.
BLOCKER_WORDS = {
    "open_deliveries": "an open delivery",
    "open_disputes": "an open dispute",
    "pending_payouts": "a payout not settled yet",
    "pending_refunds": "a refund not finished",
    "open_requests": "an open parcel",
    "active_journeys": "a trip not finished",
    "preservation_order": "a preservation order",
}


def blocker_words(code: str) -> str:
    return BLOCKER_WORDS.get(code, code.replace("_", " "))


class AccountBanForm(ConsoleForm):
    #: What the page offered when it was opened. A page left open while a
    #: colleague banned the person must not restore them, and the reverse.
    intent = forms.ChoiceField(choices=(("ban", "ban"), ("restore", "restore")), widget=forms.HiddenInput)
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Recorded in the audit log and kept internal. The person is not shown it.",
    )


def header_action(request, person) -> dict | None:
    """The person page's "Ban account" or "Restore account" link, when it applies."""

    if not has_admin_permission(request.user, BAN_PERMISSION):
        return None
    if ban_refusal(request.user, person, banned=not person.is_banned) is not None:
        return None
    return {
        "label": "Restore account" if person.is_banned else "Ban account",
        "url": reverse("admin_console:user-ban", args=(person.pk,)),
        "primary": False,
        "danger": not person.is_banned,
    }


def restore_panel(person, access) -> dict | None:
    """Restoring beside a banned account's facts. ``access`` is `header_action`."""

    if access is None or not person.is_banned:
        return None
    return {
        "form": AccountBanForm(initial={"intent": "restore"}, auto_id="id_restore_%s"),
        "url": access["url"],
    }


def account_ban(request, pk: int):
    """The ban or restore question, asked over the person page, and its answer."""

    from .console_people import _tab_url, directory_params, person_page

    person = get_object_or_404(User, pk=pk)
    banning = not person.is_banned
    refusal = ban_refusal(request.user, person, banned=banning)
    form = AccountBanForm(request.POST or None, initial={"intent": "ban" if banning else "restore"})
    back = reverse("admin_console:user-detail", args=(person.pk,))
    params = directory_params(request)
    if params:
        person._directory_params = params
        back = _tab_url(person, "overview", source="users")
    if request.method == "POST" and refusal is None and form.is_valid():
        wanted = form.cleaned_data["intent"] == "ban"
        try:
            set_account_ban(
                actor=request.user,
                user_id=person.pk,
                banned=wanted,
                reason=form.cleaned_data["reason"],
            )
        except StaffActionError as exc:
            # Someone else changed it first: show the page as it is now.
            messages.error(request, f"{exc} Nothing was changed.")
            return redirect(request.path)
        messages.success(
            request,
            "The account is banned. The person is signed out and cannot sign in."
            if wanted
            else "The account is restored. The person can sign in again.",
        )
        return redirect(back)
    name = display_name(person)
    ask = {
        "title": "Ban account" if banning else "Restore account",
        "text": str(refusal or ""),
        "cancel_url": back,
    }
    if refusal is None:
        ask.update(
            form=form,
            submit="Ban account" if banning else "Restore account",
            danger=banning,
        )
        if banning:
            blockers = ", ".join(blocker_words(code) for code in blockers_for(person))
            ask.update(
                title=f"Ban {name}?",
                text=(
                    f"{name} (account #{person.pk}) is signed out at once and cannot sign in, "
                    "including in the middle of a delivery."
                ),
                preview="admin/console/_ban_note.html",
                note="Their deliveries, payments and payouts are not changed. " + (
                    f"Outstanding obligations: {blockers}."
                    if blockers else "No outstanding deletion blockers were found."
                ),
            )
        else:
            ask.update(
                title=f"Restore {name}?",
                text=f"{name} (account #{person.pk}) becomes active again and can sign in.",
            )
    return person_page(request, person, tab="overview", ask=ask)


def preservation_panel(actor, *, person=None, deal=None):
    ids = [person.pk] if person else [deal.sender_id, deal.traveler_id]
    can_manage = has_admin_permission(actor, "manage_users")
    orders = RetentionHold.objects.filter(user_id__in=ids, released_at__isnull=True)
    return {
        "orders": orders.order_by("created_at", "pk"),
        "show_reference": can_manage,
        "editable": person is not None and can_manage and person.pk != actor.pk
        and not staff_actions.shares_case(actor.pk, person.pk),
    }


@require_POST
def preservation_order(request, pk, lift_id=None):
    get_object_or_404(User, pk=pk)
    try:
        staff_actions.change_preservation_order(
            actor=request.user, user_id=pk, lift_id=lift_id,
            reference=request.POST.get("reference", ""), reason=request.POST.get("reason", ""),
        )
    except StaffActionError as exc:
        messages.error(request, str(exc))
    else:
        messages.success(request, "Preservation order lifted." if lift_id else "Preservation order placed.")
    return redirect("admin_console:user-detail", pk=pk)
