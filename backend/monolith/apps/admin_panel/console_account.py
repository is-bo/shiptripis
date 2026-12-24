"""Banning, restoring or deleting a member's account from the person page.

Each is one audited action with a required reason, `manage_users` only (Super
Admin). The rules live in `staff_actions` (`set_account_ban`, `delete_account`):
staff accounts are changed on Staff & access and nobody bans their own account. A ban signs the person
out; it does not cancel deliveries, move money or release a payout. A deletion is
for a member who asked by email, as the public page promises; it is final.
"""

from __future__ import annotations

from django import forms
from django.contrib import messages
from django.contrib.auth import get_user_model
from django.core.exceptions import PermissionDenied, ValidationError
from django.shortcuts import get_object_or_404, redirect
from django.urls import reverse
from django.views.decorators.http import require_POST

from apps.accounts.deletion import blockers_for, has_apple_identity, reveal_retained_name
from apps.core.models import RetentionHold

from . import staff_actions

from .console_forms import ConsoleForm
from .people_links import display_name
from .permissions import has_admin_permission
from .staff_actions import (
    BAN_PERMISSION,
    StaffActionError,
    ban_refusal,
    delete_account,
    deletion_refusal,
    set_account_ban,
)

User = get_user_model()


#: What stands in the way of deleting an account, as staff read it.
BLOCKER_WORDS = {
    "open_deliveries": "an open delivery",
    "open_disputes": "an open dispute",
    "open_problems": "a problem report staff are handling",
    "pending_payouts": "a payout not settled yet",
    "pending_refunds": "a refund not finished",
    "pending_payments": "a payment still settling or contested",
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


class AccountDeleteForm(ConsoleForm):
    email = forms.EmailField(
        label="Email address the request came from",
        help_text="It must be the address of this account. It is checked, not kept.",
        widget=forms.EmailInput(attrs={"autocomplete": "off"}),
    )
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Kept for good in the audit log. Say when they asked; leave out their name and address.",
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
        "danger": not person.is_banned,
    }


def delete_action(request, person) -> dict | None:
    """The person page's "Delete account" link, when it applies."""

    if not has_admin_permission(request.user, BAN_PERMISSION):
        return None
    if deletion_refusal(request.user, person) is not None:
        return None
    return {
        "label": "Delete account",
        "url": reverse("admin_console:user-delete", args=(person.pk,)),
        "danger": True,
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

    from .console_people import person_page

    person = get_object_or_404(User, pk=pk)
    banning = not person.is_banned
    refusal = ban_refusal(request.user, person, banned=banning)
    form = AccountBanForm(request.POST or None, initial={"intent": "ban" if banning else "restore"})
    back = _back_to_person(request, person)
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
                preview="admin/console/_ask_note.html",
                note_title="A ban does not stop what is under way",
                note="Their deliveries and payments are not changed. Payouts still owed to them "
                "wait until Finance releases each one. " + (
                    f"Outstanding obligations: {blockers}."
                    if blockers else "No outstanding deletion blockers were found."
                ),
            )
        else:
            ask.update(
                title=f"Restore {name}?",
                text=(
                    f"{name} (account #{person.pk}) becomes active again and can sign in. "
                    "Payouts the ban still holds are released."
                ),
            )
    return person_page(request, person, tab="overview", ask=ask)


def _back_to_person(request, person) -> str:
    """The person's overview, keeping the People list they came from."""

    from .console_people import _tab_url, directory_params

    params = directory_params(request)
    if not params:
        return reverse("admin_console:user-detail", args=(person.pk,))
    person._directory_params = params
    return _tab_url(person, "overview", source="users")


APPLE_NOTE = (
    "They signed in with Apple: ask them to remove Wassla in their Apple Account settings, "
    "under Sign in with Apple."
)
BANNED_DELETE_NOTE = "The address stays blocked for 3 years."


def account_delete(request, pk: int):
    """The deletion question, asked over the person page, and its answer."""

    from .console_people import person_page

    person = get_object_or_404(User, pk=pk)
    back = _back_to_person(request, person)
    refusal = deletion_refusal(request.user, person)
    blockers = () if refusal else blockers_for(person)
    form = AccountDeleteForm(request.POST or None)
    apple = has_apple_identity(person)
    if request.method == "POST" and refusal is None and form.is_valid():
        try:
            kept = delete_account(
                actor=request.user,
                user_id=person.pk,
                email=form.cleaned_data["email"],
                reason=form.cleaned_data["reason"],
            )
        except StaffActionError as exc:
            if exc.code != "account_delete_email":
                messages.error(request, f"{exc} Nothing was changed.")
                return redirect(request.path)
            form.add_error("email", str(exc))
        else:
            if kept is None:
                messages.success(
                    request,
                    "The account is deleted. Answer their email to tell them it is done."
                    + (f" {APPLE_NOTE}" if apple else ""),
                )
            else:
                messages.warning(
                    request,
                    "The account is being deleted and is limited at once. "
                    + (
                        "Still open: " + ", ".join(map(blocker_words, kept))
                        + ". It deletes itself within an hour of the last one finishing"
                        if kept
                        else "Nothing is open: it deletes itself within an hour"
                    )
                    + ", and the person gets an email when it is done. Answer their email to tell them."
                    + (f" {APPLE_NOTE}" if apple else ""),
                )
            return redirect(back)
    name = display_name(person)
    ask = {"title": "Delete account", "text": str(refusal or ""), "cancel_url": back}
    if refusal is None:
        ask.update(
            form=form,
            submit="Delete account",
            danger=True,
            preview="admin/console/_ask_note.html",
            note_title="This cannot be undone",
        )
        extra_notes = (
            (f" {BANNED_DELETE_NOTE}" if person.is_banned else "")
            + (f" {APPLE_NOTE}" if apple else "")
        )
        if blockers:
            ask.update(
                title=f"Delete the account of {name}?",
                text=(
                    "Still open: " + ", ".join(map(blocker_words, blockers)) + ". "
                    "The account is limited at once: parcels without a traveler are cancelled "
                    "and refunded, trips without a delivery are cancelled, and the account "
                    "deletes itself when the rest is finished."
                ),
                note="Only for someone who asked by email. Sender addresses can be faked: write "
                "back to that address first and wait for their answer. Answer their email to tell "
                "them it has started; the person also gets an email when deletion is done."
                + extra_notes,
            )
        else:
            ask.update(
                title=f"Delete the account of {name}?",
                text=(
                    f"Account #{person.pk} is signed out for good, and the name, email address, phone and "
                    "profile are erased. Delivery, payment, ID and dispute records are kept."
                ),
                note="Only for someone who asked by email. Sender addresses can be faked: write back "
                "to that address first and wait for their answer." + extra_notes,
            )
    return person_page(request, person, tab="overview", ask=ask)


@require_POST
def retained_name_reveal(request, pk: int):
    """Audited Finance reveal of a deleted account's name kept for accounting."""

    from .console_people import person_page

    person = get_object_or_404(User, pk=pk)
    if not (
        has_admin_permission(request.user, "view_payout_sensitive")
        and (
            has_admin_permission(request.user, "view_payment_orders")
            or has_admin_permission(request.user, "view_payment_attempts")
        )
    ):
        raise PermissionDenied("Finance sensitive capability required.")
    revealed = None
    try:
        revealed = reveal_retained_name(
            actor=request.user,
            user_id=person.pk,
            reason=request.POST.get("reason", ""),
        )
    except (ValidationError, PermissionDenied) as exc:
        messages.error(request, " ".join(getattr(exc, "messages", None) or [str(exc)]))
    return person_page(request, person, tab="payments", retained_name=revealed)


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
