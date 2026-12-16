"""Manual EUR payout rules: countries, bank-detail validation and the switch.

A Traveler whose bank is in a country Stripe Connect does not pay out to is
paid in euros by hand: the Sender pays Wassla by card as usual, and staff send
the euro amount from the platform bank account and record the receipt. The
country list is one constant so adding GB, US or CA later edits one tuple.
"""

from __future__ import annotations

import re

from django.core.exceptions import ValidationError

#: Countries whose banks cannot receive a Stripe Connect payout here and are
#: paid in EUR by hand instead. Algeria is never in this list: it stays on the
#: dinar rail.
MANUAL_EUR_COUNTRIES = ("AE", "TR", "CN", "QA", "SA", "MA", "TN")

#: Countries in the SWIFT IBAN registry with their IBAN lengths. A country in
#: MANUAL_EUR_COUNTRIES that is absent here (CN and MA; US and CA if added
#: later) uses a plain bank account number instead. Morocco is not in the IBAN
#: registry.
IBAN_COUNTRY_LENGTHS = {
    "AE": 23,
    "DE": 22,
    "ES": 24,
    "FR": 27,
    "GB": 22,
    "QA": 29,
    "SA": 24,
    "TN": 24,
    "TR": 26,
}


class ManualEurPayoutsDisabled(ValidationError):
    """The payment policy has manual euro payouts switched off."""

    code = "manual_eur_payouts_disabled"


def manual_eur_enabled() -> bool:
    """Read the policy switch at the moment of the action; fail closed."""

    from apps.core.business_settings import NoActiveBusinessSettings

    from .policy import InvalidPaymentPolicy, phase3_policy

    try:
        return phase3_policy().payout.manual_eur_enabled
    except (NoActiveBusinessSettings, InvalidPaymentPolicy):
        return False


def normalize_bank_country(country) -> str:
    code = str(country or "").strip().upper()
    if code not in MANUAL_EUR_COUNTRIES:
        raise ValidationError(
            {"bank_country": "Choose a supported manual payout country."}
        )
    return code


def _iban_mod97(value: str) -> int:
    rearranged = value[4:] + value[:4]
    digits = "".join(
        str(ord(char) - ord("A") + 10) if char.isalpha() else char
        for char in rearranged
    )
    return int(digits) % 97


def _valid_iban(value: str, country: str) -> bool:
    length = IBAN_COUNTRY_LENGTHS[country]
    if (
        len(value) != length
        or not re.fullmatch(r"[A-Z]{2}[0-9]{2}[A-Z0-9]+", value)
        or value[:2] != country
    ):
        return False
    return _iban_mod97(value) == 1


def validate_manual_eur_bank(*, bank_country, iban, bic) -> dict:
    """Validate and normalize one manual EUR bank destination.

    Spaces are stripped and letters uppercased. Errors name the expected shape
    and never repeat a value. The returned keys are the only trusted values the
    submit service stores.
    """

    errors: dict[str, str] = {}
    country = str(bank_country or "").strip().upper()
    if country not in MANUAL_EUR_COUNTRIES:
        errors["bank_country"] = "Choose a supported manual payout country."
    bic_value = "".join(str(bic or "").split()).upper()
    if (
        not re.fullmatch(r"[A-Z0-9]{8}([A-Z0-9]{3})?", bic_value)
        or (country and bic_value[4:6] != country)
    ):
        errors["bic"] = "Enter the 8 or 11 character SWIFT/BIC for this bank country."
    account = "".join(str(iban or "").split()).upper()
    if country in IBAN_COUNTRY_LENGTHS:
        if not _valid_iban(account, country):
            errors["iban"] = "Enter a valid IBAN for this bank country."
    elif not re.fullmatch(r"[A-Z0-9]{6,34}", account):
        errors["iban"] = "Enter the account number (6 to 34 letters or digits)."
    if errors:
        raise ValidationError(errors)
    return {
        "bank_country": country,
        "iban": account,
        "bic": bic_value,
        "iban_last_four": account[-4:],
    }
