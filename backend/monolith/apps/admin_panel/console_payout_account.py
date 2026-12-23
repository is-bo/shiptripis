"""Retiring a Stripe payout account and reviewing a replacement.

For an account opened for the wrong country: Stripe never changes an account's
country, so Finance retires it and the Traveler's next onboarding opens a new
one for the country now declared. The rule, the locks and the audit row live in
`apps.finance.payout_accounts.retire_account`; this view only collects the reason.
"""

from __future__ import annotations

from django import forms
from django.contrib import messages
from django.core.exceptions import PermissionDenied, ValidationError
from django.shortcuts import get_object_or_404, redirect
from django.views.decorators.http import require_POST

from apps.finance.models import Payout, StripePayoutAccount
from apps.finance.payout_accounts import account_country, mask_account, retire_account
from apps.finance.payout_destination import approve_change, review_change

from .console_forms import ConsoleForm
from .console_people import _tab_url
from .permissions import has_all_admin_permissions


class PayoutAccountReasonForm(ConsoleForm):
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Recorded in the audit log. The traveler is not shown it.",
    )


def payout_account_retire(request, pk: int):
    """`retry_payouts` only; the guard is on the URL, the domain re-checks it."""

    from .console_views import _payout_accounts_page, _require_finance_mode

    account = get_object_or_404(
        StripePayoutAccount.objects.select_related("traveler"), pk=pk
    )
    _require_finance_mode(request, account.provider_mode)
    back = _tab_url(account.traveler, "payouts")
    form = PayoutAccountReasonForm(request.POST or None)
    if request.method == "POST" and form.is_valid():
        try:
            retire_account(
                actor=request.user,
                account_id=account.pk,
                reason=form.cleaned_data["reason"],
            )
        except (ValidationError, PermissionDenied) as exc:
            form.add_error(None, " ".join(getattr(exc, "messages", None) or [str(exc)]))
        else:
            messages.success(
                request,
                "The Stripe payout account is retired. The traveler's next payout setup "
                "opens a new account for the country they declare.",
            )
            return redirect(back)
    name = (account.traveler.full_name or "").split(" ")[0] or "the traveler"
    return _payout_accounts_page(
        request,
        ask={
            "title": f"Retire {name}’s Stripe account?",
            "text": (
                f"Account {mask_account(account.provider_account_id)}, opened for "
                f"{account_country(account)} in {account.provider_mode} mode. "
                "Stripe cannot change the country of an account."
            ),
            "preview": "admin/console/_retire_effects.html",
            "form": form,
            "submit": "Retire account",
            "danger": True,
            "cancel_url": back,
        },
    )


def _may_approve(actor, payout):
    return actor.pk not in (payout.traveler_id, payout.deal.sender_id) and has_all_admin_permissions(
        actor, "review_payout_profiles", "view_payout_sensitive"
    )


def destination_review(actor, payout):
    if not _may_approve(actor, payout):
        return None
    change = review_change(payout)
    return {**change, "form": PayoutAccountReasonForm()} if change else None


@require_POST
def approve_destination(request, pk: int, confirmation_reference):
    from .console_views import _require_finance_mode

    payout = get_object_or_404(Payout.objects.select_related("deal"), pk=pk)
    _require_finance_mode(request, payout.provider_mode)
    if not _may_approve(request.user, payout):
        raise PermissionDenied("Independent payout review is required.")
    form = PayoutAccountReasonForm(request.POST)
    if form.is_valid():
        try:
            approve_change(
                actor=request.user,
                payout_id=payout.pk,
                confirmation_reference=confirmation_reference,
                reason=form.cleaned_data["reason"],
            )
        except ValidationError:
            messages.error(
                request, "The payout or account changed. Review the current details."
            )
        else:
            messages.success(
                request, "Destination approved. The usual payout checks still apply."
            )
    else:
        messages.error(request, "Enter a reason of up to 500 characters.")
    return redirect("admin_console:payout-detail", pk=payout.pk)
