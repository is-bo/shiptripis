"""State, copy, template and privacy tests for the payout setup screens."""

from __future__ import annotations

import html as html_lib
import re

import pytest
from django.template.loader import render_to_string

from apps.finance.guest_web import LANGUAGES
from apps.finance.models import FinanceHold
from apps.finance.payout_setup_web import (
    FORM_GLOSSARY_EN,
    FORM_GLOSSARY_FR,
    SETUP_COPY,
    SETUP_STATES,
    setup_context,
    setup_state,
)
from apps.finance.providers.stripe_connect import payout_currency
from config.settings.connect import CONNECT_COUNTRY_CEILING
from .test_phase8fh2_accounts import h2, make_account, traveler  # noqa: F401

TEMPLATE = "payments/payout_setup.html"

STATE_CASES = [
    ("ready", {}, False, False, "ready"),
    ("ready_left_form", {}, False, True, "ready"),
    ("compliance_hold", {}, True, False, "problem"),
    ("compliance_hold_left", {}, True, True, "problem"),
    ("replaced", {"active": False}, False, False, "problem"),
    ("replaced_left", {"active": False}, False, True, "problem"),
    (
        "country_closed",
        {"declared_country": "DE", "verified_country": "DE"},
        False,
        False,
        "problem",
    ),
    (
        "country_closed_left",
        {"declared_country": "DE", "verified_country": "DE"},
        False,
        True,
        "problem",
    ),
    (
        "terminal_disabled",
        {"disabled_reason": "rejected.fraud"},
        False,
        False,
        "problem",
    ),
    (
        "terminal_disabled_left",
        {"disabled_reason": "rejected.fraud"},
        False,
        True,
        "problem",
    ),
    (
        "wrong_schedule",
        {"payout_schedule_interval": "daily"},
        False,
        False,
        "problem",
    ),
    (
        "wrong_schedule_left",
        {"payout_schedule_interval": "daily"},
        False,
        True,
        "problem",
    ),
    ("mode_mismatch", {"provider_mode": "live"}, False, False, "problem"),
    ("mode_mismatch_left", {"provider_mode": "live"}, False, True, "problem"),
    ("platform_mismatch", {"platform_id": "acct_other"}, False, False, "problem"),
    ("platform_mismatch_left", {"platform_id": "acct_other"}, False, True, "problem"),
    (
        "pending_cap_details_unsubmitted",
        {"transfers_status": "pending", "details_submitted": False},
        False,
        False,
        "start",
    ),
    (
        "pending_cap_details_unsubmitted_left",
        {"transfers_status": "pending", "details_submitted": False},
        False,
        True,
        "unfinished",
    ),
    (
        "unrequested_details_unsubmitted",
        {"transfers_status": "unrequested", "details_submitted": False},
        False,
        False,
        "start",
    ),
    (
        "unrequested_details_unsubmitted_left",
        {"transfers_status": "unrequested", "details_submitted": False},
        False,
        True,
        "unfinished",
    ),
    (
        "unchecked_details_unsubmitted",
        {"readiness_checked_at": None, "details_submitted": False},
        False,
        False,
        "start",
    ),
    (
        "unchecked_details_unsubmitted_left",
        {"readiness_checked_at": None, "details_submitted": False},
        False,
        True,
        "unfinished",
    ),
    (
        "missing_bank",
        {"details_submitted": True, "eur_bank_present": False},
        False,
        False,
        "missing",
    ),
    (
        "missing_bank_left",
        {"details_submitted": True, "eur_bank_present": False},
        False,
        True,
        "missing",
    ),
    (
        "requirements_past_due",
        {"details_submitted": True, "past_due_codes": ["individual.id_number"]},
        False,
        False,
        "missing",
    ),
    (
        "requirements_past_due_left",
        {"details_submitted": True, "past_due_codes": ["individual.id_number"]},
        False,
        True,
        "missing",
    ),
    (
        "requirements_due",
        {"details_submitted": True, "requirement_codes": ["external_account"]},
        False,
        False,
        "missing",
    ),
    (
        "requirements_due_left",
        {"details_submitted": True, "requirement_codes": ["external_account"]},
        False,
        True,
        "missing",
    ),
    (
        "unchecked_details_submitted",
        {"details_submitted": True, "readiness_checked_at": None},
        False,
        False,
        "missing",
    ),
    (
        "unchecked_details_submitted_left",
        {"details_submitted": True, "readiness_checked_at": None},
        False,
        True,
        "missing",
    ),
    (
        "transfers_pending_submitted",
        {"details_submitted": True, "transfers_status": "pending"},
        False,
        False,
        "checking",
    ),
    (
        "transfers_pending_submitted_left",
        {"details_submitted": True, "transfers_status": "pending"},
        False,
        True,
        "checking",
    ),
    (
        "payouts_not_enabled",
        {"details_submitted": True, "payouts_enabled": False},
        False,
        False,
        "checking",
    ),
    (
        "payouts_not_enabled_left",
        {"details_submitted": True, "payouts_enabled": False},
        False,
        True,
        "checking",
    ),
    (
        "pending_verification",
        {
            "details_submitted": True,
            "pending_verification_codes": ["individual.verification.document"],
        },
        False,
        False,
        "checking",
    ),
    (
        "pending_verification_left",
        {
            "details_submitted": True,
            "pending_verification_codes": ["individual.verification.document"],
        },
        False,
        True,
        "checking",
    ),
    (
        "under_review",
        {"details_submitted": True, "disabled_reason": "under_review"},
        False,
        False,
        "checking",
    ),
    (
        "under_review_left",
        {"details_submitted": True, "disabled_reason": "under_review"},
        False,
        True,
        "checking",
    ),
]


@pytest.mark.parametrize(
    "name,overrides,with_hold,left_form,expected",
    STATE_CASES,
    ids=[case[0] for case in STATE_CASES],
)
def test_setup_state_matrix(
    traveler,  # noqa: F811
    name,
    overrides,
    with_hold,
    left_form,
    expected,
):
    account = make_account(
        traveler,
        provider_account_id=f"acct_1TEST_{name}",
        **overrides,
    )
    if with_hold:
        FinanceHold.objects.create(
            account=account,
            kind="compliance",
            reason_code="review",
            source_reference="x",
        )
    assert setup_state(account, left_form=left_form) == expected


def test_copy_keys_nonempty_and_localized():
    assert set(SETUP_COPY) == set(LANGUAGES)
    en_keys = set(SETUP_COPY["en"])
    assert {"loading", "noscript"} <= en_keys
    for lang in LANGUAGES:
        copy = SETUP_COPY[lang]
        assert set(copy) == en_keys
        for key, value in copy.items():
            assert isinstance(value, str) and value.strip(), (lang, key)
    for key in en_keys:
        assert SETUP_COPY["fr"][key] != SETUP_COPY["en"][key], ("fr", key)
        assert SETUP_COPY["ar"][key] != SETUP_COPY["en"][key], ("ar", key)
    assert len(FORM_GLOSSARY_FR) > 0
    assert len(FORM_GLOSSARY_EN) > 0
    for term, meaning in (*FORM_GLOSSARY_FR, *FORM_GLOSSARY_EN):
        assert term.strip() and meaning.strip()


def test_copy_never_names_a_number_of_steps():
    number_of_steps = re.compile(
        r"\b\d+\s*(steps?|étapes?)\b|خطوتان|خطوتين|\d+\s*خطوات",
        re.IGNORECASE,
    )
    for lang, copy in SETUP_COPY.items():
        for key, value in copy.items():
            assert not number_of_steps.search(value), (lang, key, value)


@pytest.mark.parametrize("lang", LANGUAGES)
@pytest.mark.parametrize("state", SETUP_STATES)
def test_every_state_renders_in_every_language(lang, state):
    nonce = "test-nonce-value"
    page_data = (
        {
            "key": "pk_test_screen",
            "locale": "en" if lang == "en" else "fr",
            "url": "/payouts/stripe/setup",
            "lang": lang,
            "fonts": [],
        }
        if state in ("start", "missing")
        else None
    )
    context = setup_context(lang, state, nonce=nonce, page_data=page_data)
    rendered = render_to_string(TEMPLATE, context)
    text = html_lib.unescape(rendered)
    t = SETUP_COPY[lang]

    expected_dir = "rtl" if lang == "ar" else "ltr"
    assert f'<html lang="{lang}" dir="{expected_dir}">' in rendered
    assert '<meta name="referrer" content="strict-origin">' in rendered
    assert context["heading"] in text
    assert 'role="status"' in rendered

    if state in ("start", "missing"):
        assert '<div id="payout-form" class="stripe" dir="ltr"></div>' in rendered
        assert text.index(context["heading"]) < rendered.index('id="payout-form"')
        assert (
            f'<div id="loading" class="loading" role="status" aria-label="{t["loading"]}">'
            in text
        )
        assert '<div class="skel"></div>' in rendered
        assert '<div class="skel tall"></div>' in rendered
        assert "<noscript><style>#loading{display:none}</style>" in rendered
        assert t["noscript"] in text
        assert '<script id="setup-data" type="application/json">' in rendered
        assert (
            f'<script id="stripe-connect-js" nonce="{nonce}" '
            'src="https://connect-js.stripe.com/v1.0/connect.js" async></script>'
            in rendered
        )
        script_tags = re.findall(r"<script\b[^>]*>", rendered, re.IGNORECASE)
        executable = [tag for tag in script_tags if 'type="application/json"' not in tag]
        assert len(executable) == 2
        assert all(f'nonce="{nonce}"' in tag for tag in executable)
    else:
        assert "<script" not in rendered.lower()
        assert 'id="payout-form"' not in rendered
        assert 'id="loading"' not in rendered
        assert "<noscript" not in rendered.lower()

    if lang == "ar" and state in ("start", "missing"):
        assert '<details class="glossary">' in rendered
        assert 'name="form_lang"' in rendered
        assert 'value="fr" checked' in rendered
        assert 'value="en"' in rendered
        assert t["glossary_fr_heading"] in text
        assert t["glossary_en_heading"] in text
        for word, meaning in (*FORM_GLOSSARY_FR, *FORM_GLOSSARY_EN):
            assert word in text
            assert meaning in text
    else:
        assert 'class="glossary"' not in rendered
        assert 'name="form_lang"' not in rendered

    if state != "ready":
        status_block = re.search(
            r'<div[^>]*role="status"[^>]*>(.*?)</div>', rendered, re.DOTALL
        )
        assert status_block is not None
        assert t["ready_title"] not in html_lib.unescape(status_block.group(1))
        assert t["ready_body"] not in text
        if state != "checking":
            # `checking` quotes the approved drawing line ("when your account
            # becomes ready or if anything is missing"); no other state does.
            assert t["ready_title"] not in text

    if state == "unfinished":
        assert f'href="?lang={lang}"' in rendered
        assert context["app_link"] in rendered
    elif state == "error":
        assert f'href="?lang={lang}"' in rendered
        assert context["app_link"] in rendered
    elif state in ("checking", "ready", "problem", "expired"):
        assert context["app_link"] in rendered


@pytest.mark.parametrize("lang", LANGUAGES)
@pytest.mark.parametrize("state", SETUP_STATES)
def test_rendered_page_leaks_no_account_data(traveler, lang, state):  # noqa: F811
    account = make_account(
        traveler,
        provider_account_id="acct_1PRIVACYsecret",
        declared_country="FR",
        verified_country="FR",
    )
    context = setup_context(lang, state)
    html = render_to_string(TEMPLATE, context)
    for forbidden in (
        traveler.email,
        account.provider_account_id,
        "France",
        "فرنسا",
    ):
        assert forbidden not in html


_NON_EUR_EXPECTATIONS = {
    ("GB", "en"): (
        "Receive your earnings",
        "Your earnings are counted in euros and reach your bank in British pounds. You only do this once. Have ready:",
        "Your bank details",
        "An account in your name, in British pounds",
        "Your bank details go straight to Stripe. Wassla never sees them.",
    ),
    ("US", "en"): (
        "Receive your earnings",
        "Your earnings are counted in euros and reach your bank in US dollars. You only do this once. Have ready:",
        "Your bank details",
        "An account in your name, in US dollars",
        "Your bank details go straight to Stripe. Wassla never sees them.",
    ),
    ("CA", "en"): (
        "Receive your earnings",
        "Your earnings are counted in euros and reach your bank in Canadian dollars. You only do this once. Have ready:",
        "Your bank details",
        "An account in your name, in Canadian dollars",
        "Your bank details go straight to Stripe. Wassla never sees them.",
    ),
    ("CH", "en"): (
        "Receive your earnings",
        "Your earnings are counted in euros and reach your bank in Swiss francs. You only do this once. Have ready:",
        "Your IBAN",
        "An account in your name, in Swiss francs",
        "Your IBAN goes straight to Stripe. Wassla never sees it.",
    ),
    ("GB", "fr"): (
        "Recevez vos gains",
        "Vos gains sont comptés en euros et arrivent sur votre compte en livres sterling. À faire une seule fois. Ayez sous la main :",
        "Vos coordonnées bancaires",
        "Un compte à votre nom, en livres sterling",
        "Vos coordonnées bancaires vont directement à Stripe. Wassla ne les voit pas.",
    ),
    ("US", "fr"): (
        "Recevez vos gains",
        "Vos gains sont comptés en euros et arrivent sur votre compte en dollars américains. À faire une seule fois. Ayez sous la main :",
        "Vos coordonnées bancaires",
        "Un compte à votre nom, en dollars américains",
        "Vos coordonnées bancaires vont directement à Stripe. Wassla ne les voit pas.",
    ),
    ("CA", "fr"): (
        "Recevez vos gains",
        "Vos gains sont comptés en euros et arrivent sur votre compte en dollars canadiens. À faire une seule fois. Ayez sous la main :",
        "Vos coordonnées bancaires",
        "Un compte à votre nom, en dollars canadiens",
        "Vos coordonnées bancaires vont directement à Stripe. Wassla ne les voit pas.",
    ),
    ("CH", "fr"): (
        "Recevez vos gains",
        "Vos gains sont comptés en euros et arrivent sur votre compte en francs suisses. À faire une seule fois. Ayez sous la main :",
        "Votre IBAN",
        "Un compte à votre nom, en francs suisses",
        "Votre IBAN va directement à Stripe. Wassla ne le voit pas.",
    ),
    ("GB", "ar"): (
        "استلم أرباحك",
        "تُحسب أرباحك باليورو وتصل إلى حسابك بالجنيه الإسترليني. خطوة تقوم بها مرة واحدة. جهّز ما يلي:",
        "بيانات حسابك المصرفي",
        "حساب باسمك بالجنيه الإسترليني",
        "تصل بيانات حسابك المصرفي إلى Stripe مباشرة. لا تراها Wassla.",
    ),
    ("US", "ar"): (
        "استلم أرباحك",
        "تُحسب أرباحك باليورو وتصل إلى حسابك بالدولار الأمريكي. خطوة تقوم بها مرة واحدة. جهّز ما يلي:",
        "بيانات حسابك المصرفي",
        "حساب باسمك بالدولار الأمريكي",
        "تصل بيانات حسابك المصرفي إلى Stripe مباشرة. لا تراها Wassla.",
    ),
    ("CA", "ar"): (
        "استلم أرباحك",
        "تُحسب أرباحك باليورو وتصل إلى حسابك بالدولار الكندي. خطوة تقوم بها مرة واحدة. جهّز ما يلي:",
        "بيانات حسابك المصرفي",
        "حساب باسمك بالدولار الكندي",
        "تصل بيانات حسابك المصرفي إلى Stripe مباشرة. لا تراها Wassla.",
    ),
    ("CH", "ar"): (
        "استلم أرباحك",
        "تُحسب أرباحك باليورو وتصل إلى حسابك بالفرنك السويسري. خطوة تقوم بها مرة واحدة. جهّز ما يلي:",
        "رقم حسابك (IBAN)",
        "حساب باسمك بالفرنك السويسري",
        "يصل رقم حسابك إلى Stripe مباشرة. لا تراه Wassla.",
    ),
}


@pytest.mark.parametrize("country", CONNECT_COUNTRY_CEILING)
@pytest.mark.parametrize("lang", LANGUAGES)
def test_start_screen_matches_bank_currency_for_every_connect_country(country, lang):
    currency = payout_currency(country)
    context = setup_context(lang, "start", bank_currency=currency)
    rendered = render_to_string(TEMPLATE, context)
    text = html_lib.unescape(rendered)

    assert "country" not in context
    if currency == "eur":
        t = SETUP_COPY[lang]
        expected = (
            t["start_title"],
            t["start_body"],
            t["need_iban_title"],
            t["need_iban_body"],
            t["iban_hint"],
        )
    else:
        expected = _NON_EUR_EXPECTATIONS[(country, lang)]

    title, body, bank_title, bank_body, hint = expected
    assert context["heading"] == title
    assert context["body"] == body
    for snippet in expected:
        assert snippet in text, (country, lang, snippet)

    if country in ("GB", "US", "CA"):
        assert "IBAN" not in text
    else:
        assert "IBAN" in text

    if country in ("GB", "US", "CA", "CH"):
        assert SETUP_COPY[lang]["start_title"] not in text
