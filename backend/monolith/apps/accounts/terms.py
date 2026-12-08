"""Accepting the Terms, with the 18+ declaration (Google Play closed test, package A1).

The one home of the rule. One checkbox says both "I am 18 or older" and "I
accept the Terms"; the server records each acceptance (`TermsAcceptance`) and
refuses an account that has not accepted the version published now. The box
always refers to the text live at https://wassla.eu/terms, so the server
records `CURRENT_VERSION` at the moment of the tick.

**Version.** `CURRENT_VERSION` is the date of the published Terms text. A
material change to the text bumps it, in the same pull request that keeps a
copy of the replaced text; every member then accepts again before their next
new listing, offer, payment, review or profile change
(`permissions.TermsAcceptedToWrite`). What they already started (a delivery
under way, its codes, chat, problem reports, disputes, payouts, deleting the
account) keeps working.

**Who.** A member accepts as their account: at password sign-up, with a Google
or Apple sign-in that brings the version, or later from the app
(`POST /api/me/terms`). A guest payer accepts for the payment link they pay
with, on both guest checkout entry points.
"""

from __future__ import annotations

from django.db import IntegrityError, transaction

from apps.core.languages import normalize_communication_language

from .models import TermsAcceptance, User

#: The date of the Terms text now published at /terms. Bump on a material change.
CURRENT_VERSION = "2026-12-08"

#: Where the text of `CURRENT_VERSION` is published.
TERMS_URL = "https://wassla.eu/terms"

#: The stable code of a refusal for a missing or out-of-date acceptance.
TERMS_REQUIRED = "terms_required"


def has_accepted(user) -> bool:
    return getattr(user, "terms_version", "") == CURRENT_VERSION


def accept_for_member(user: User, *, language: str = "") -> None:
    """Record that ``user`` accepts the current version. A repeat is a no-op."""

    with transaction.atomic():
        updated = User.objects.filter(pk=user.pk).exclude(
            terms_version=CURRENT_VERSION
        ).update(terms_version=CURRENT_VERSION)
        if updated:
            TermsAcceptance.objects.create(
                user=user,
                version=CURRENT_VERSION,
                language=normalize_communication_language(
                    language or user.preferred_language
                ),
            )
    user.terms_version = CURRENT_VERSION


def accept_for_guest(guest_link, *, email: str, language: str) -> None:
    """Record that the payer of ``guest_link`` accepts the current version, once."""

    try:
        with transaction.atomic():
            TermsAcceptance.objects.create(
                guest_link=guest_link,
                guest_email=email,
                version=CURRENT_VERSION,
                language=normalize_communication_language(language),
            )
    except IntegrityError:
        # A repeat or concurrent tap on the same link: the first one is the record.
        pass
