"""Accepting the Terms with the 18+ declaration (package A1, `apps.accounts.terms`).

Members here start without an acceptance (`terms_unaccepted`), so the rule is
tested as a new account meets it.
"""

from __future__ import annotations

from unittest.mock import patch

import pytest
from django.test import Client, TestCase, override_settings
from django.urls import reverse
from django.utils import translation
from rest_framework.test import APIClient

from apps.accounts import terms
from apps.accounts.models import TermsAcceptance, User
from apps.finance.models import PaymentAttempt
from apps.finance.services import create_guest_link
from apps.finance.tests.factories import build_scenario
from apps.finance.tests.test_guest_payment import _enable_mock
from apps.notifications.outbox import _recipient_delivery_code

from .apple_support import BUNDLE_ID, serve_keys
from .test_social_sign_in import EMAIL, PASSWORD, PROVIDERS, google_sign_in

pytestmark = [pytest.mark.terms_unaccepted, pytest.mark.usefixtures("simulated_stripe")]

SIGN_UP = reverse("auth-sign-up")
ME_TERMS = reverse("me-terms")

#: Every route that starts something new, with the method it is refused on.
GOVERNED = (
    ("post", reverse("parcels-delivery-v1-create")),
    ("post", reverse("journeys-list-create")),
    ("post", reverse("journeys-publish", args=[1])),
    ("post", reverse("matches-propose-v1")),
    ("post", reverse("offers-counter-v1", args=[1])),
    ("post", reverse("offers-raise-v1", args=[1])),
    ("post", reverse("offers-accept", args=[1])),
    ("post", reverse("discovery-request-interest", args=[1])),
    ("post", reverse("ratings-submit", args=[1])),
    ("post", reverse("finance-order-checkout", args=["00000000-0000-0000-0000-000000000000"])),
    ("put", reverse("me-photo")),
)


def sign_up_body(**extra):
    return {
        "full_name": "Amina Test",
        "email": "amina@example.com",
        "password": PASSWORD,
        "phone": "+213555111222",
        "preferred_language": "fr",
        **extra,
    }


def member(**fields) -> User:
    return User.objects.create_user(
        username=fields.get("email", "member@example.com"),
        email=fields.pop("email", "member@example.com"),
        password=PASSWORD,
        full_name="Member",
        is_email_verified=True,
        **fields,
    )


def client_for(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user=user)
    return client


class SignUpTests(TestCase):
    def test_sign_up_needs_the_ticked_box(self):
        for body, code in (
            (sign_up_body(), "required"),
            (sign_up_body(accept_terms=False), terms.TERMS_REQUIRED),
        ):
            with self.subTest(code=code):
                response = APIClient().post(SIGN_UP, body, format="json")
                self.assertEqual(response.status_code, 400)
                self.assertEqual(response.data["accept_terms"][0].code, code)
        self.assertFalse(User.objects.exists())
        self.assertFalse(TermsAcceptance.objects.exists())

    def test_sign_up_records_the_current_version_in_the_persons_language(self):
        response = APIClient().post(SIGN_UP, sign_up_body(accept_terms=True), format="json")

        self.assertEqual(response.status_code, 201, response.data)
        self.assertIs(response.data["user"]["terms_accepted"], True)
        user = User.objects.get()
        self.assertEqual(user.terms_version, terms.CURRENT_VERSION)
        row = TermsAcceptance.objects.get()
        self.assertEqual(
            (row.user_id, row.version, row.language, row.adult_declared, row.guest_link_id),
            (user.pk, terms.CURRENT_VERSION, "fr", True, None),
        )


@override_settings(APPLE_SIGN_IN_CLIENT_IDS=[BUNDLE_ID])
class SocialSignInTests(TestCase):
    def setUp(self):
        self.enterContext(serve_keys())

    def test_a_new_account_without_the_box_has_not_accepted(self):
        for provider, sign_in in PROVIDERS.items():
            with self.subTest(provider=provider):
                response = sign_in()
                self.assertEqual(response.status_code, 200, response.data)
                self.assertIs(response.data["user"]["terms_accepted"], False)
                self.assertFalse(TermsAcceptance.objects.exists())
                User.objects.all().delete()

    def test_the_ticked_box_is_recorded_with_the_sign_in(self):
        for provider, sign_in in PROVIDERS.items():
            with self.subTest(provider=provider):
                response = sign_in(accept_terms=True)
                self.assertEqual(response.status_code, 200, response.data)
                self.assertIs(response.data["user"]["terms_accepted"], True)
                user = User.objects.get(email=EMAIL)
                self.assertEqual(
                    list(TermsAcceptance.objects.values_list("user_id", "version")),
                    [(user.pk, terms.CURRENT_VERSION)],
                )
                TermsAcceptance.objects.all().delete()
                User.objects.all().delete()

    def test_an_unproven_acceptance_does_not_bind_the_owner_who_claims_the_account(self):
        squatter = APIClient().post(
            SIGN_UP, sign_up_body(email=EMAIL, accept_terms=True), format="json"
        )
        self.assertEqual(squatter.status_code, 201, squatter.data)

        response = google_sign_in()

        self.assertEqual(response.status_code, 200, response.data)
        self.assertIs(response.data["user"]["terms_accepted"], False)
        self.assertEqual(User.objects.get(email=EMAIL).terms_version, "")
        # The squatter's acceptance stays on record as theirs; nothing is rewritten.
        self.assertEqual(TermsAcceptance.objects.count(), 1)

    def test_the_owner_who_claims_with_the_box_ticked_accepts_for_themselves(self):
        APIClient().post(SIGN_UP, sign_up_body(email=EMAIL, accept_terms=True), format="json")

        response = google_sign_in(accept_terms=True)

        self.assertIs(response.data["user"]["terms_accepted"], True)
        self.assertEqual(TermsAcceptance.objects.count(), 2)


class GateTests(TestCase):
    def test_every_new_action_is_refused_until_the_terms_are_accepted(self):
        client = client_for(member())
        for method, url in GOVERNED:
            with self.subTest(url=url):
                response = getattr(client, method)(url, {}, format="json")
                self.assertEqual(response.status_code, 403, response.content)
                self.assertEqual(response.data["code"], terms.TERMS_REQUIRED)

    def test_reading_and_taking_down_stay_open(self):
        client = client_for(member())
        self.assertEqual(client.get(reverse("journeys-list-create")).status_code, 200)
        self.assertEqual(client.get(reverse("me")).status_code, 200)
        self.assertEqual(client.delete(reverse("me-photo")).status_code, 204)
        self.assertEqual(client.get(reverse("me-deletion")).status_code, 200)

    def test_accepting_opens_the_gate_and_a_repeat_records_nothing(self):
        user = member(preferred_language="ar")
        client = client_for(user)
        self.assertEqual(client.post(ME_TERMS, {}, format="json").status_code, 400)
        self.assertEqual(
            client.post(ME_TERMS, {"accept_terms": False}, format="json").status_code, 400
        )

        first = client.post(ME_TERMS, {"accept_terms": True}, format="json")
        second = client.post(ME_TERMS, {"accept_terms": True}, format="json")

        self.assertEqual(first.status_code, 200, first.data)
        self.assertIs(first.data["terms_accepted"], True)
        self.assertEqual(second.status_code, 200)
        row = TermsAcceptance.objects.get()
        self.assertEqual((row.user_id, row.language), (user.pk, "ar"))
        response = client.post(reverse("journeys-list-create"), {}, format="json")
        self.assertNotEqual(response.status_code, 403)

    def test_a_new_version_asks_everyone_again(self):
        user = member()
        client = client_for(user)
        client.post(ME_TERMS, {"accept_terms": True}, format="json")

        with patch.object(terms, "CURRENT_VERSION", "2099-01-01"):
            self.assertIs(client.get(reverse("me")).data["terms_accepted"], False)
            refused = client.post(reverse("matches-propose-v1"), {}, format="json")
            self.assertEqual(refused.data["code"], terms.TERMS_REQUIRED)
            client.post(ME_TERMS, {"accept_terms": True}, format="json")
            self.assertIs(client.get(reverse("me")).data["terms_accepted"], True)

        self.assertEqual(
            list(TermsAcceptance.objects.order_by("pk").values_list("version", flat=True)),
            [terms.CURRENT_VERSION, "2099-01-01"],
        )


class GuestPayerTests(TestCase):
    def setUp(self):
        _enable_mock()
        scenario = build_scenario(prefix="terms-guest")
        scenario.accept(reward_eur_cents=3_200)
        order = scenario.balance_order()
        issued = create_guest_link(order_id=order.pk, actor_id=scenario.sender.pk, label="Aunt")
        self.link = issued.link
        self.api = reverse("finance-guest-checkout", args=[issued.token])
        self.page = f"/pay/guest/{issued.token}"

    def test_the_app_checkout_needs_the_ticked_box(self):
        for body, code in (
            ({"provider": "stripe"}, "required"),
            ({"provider": "stripe", "accept_terms": False}, terms.TERMS_REQUIRED),
        ):
            with self.subTest(code=code):
                response = APIClient().post(self.api, body, format="json")
                self.assertEqual(response.status_code, 400)
                self.assertEqual(response.data["accept_terms"][0].code, code)
        self.assertFalse(PaymentAttempt.objects.exists())
        self.assertFalse(TermsAcceptance.objects.exists())

    def test_the_app_checkout_records_the_payer_once_for_the_link(self):
        body = {"provider": "stripe", "accept_terms": True}
        first = APIClient().post(self.api, body, format="json")
        again = APIClient().post(self.api, body, format="json")

        self.assertIn(first.status_code, (200, 201), first.data)
        self.assertIn(again.status_code, (200, 201), again.data)
        row = TermsAcceptance.objects.get()
        self.assertEqual(
            (row.guest_link_id, row.user_id, row.version),
            (self.link.pk, None, terms.CURRENT_VERSION),
        )

    @override_settings(TRANSACTIONAL_EMAIL_ENABLED=True)
    def test_the_page_asks_for_the_box_and_keeps_what_was_typed(self):
        page = Client().get(self.page).content.decode()
        self.assertIn('name="accept_terms"', page)
        self.assertIn('href="https://wassla.eu/terms"', page)

        missing = Client(enforce_csrf_checks=True).post(
            self.page,
            {"provider": "stripe", "email": "aunt@example.com", "lang": "en"},
            secure=True,
            HTTP_ORIGIN="null",
        )

        self.assertEqual(missing.status_code, 400)
        body = missing.content.decode()
        self.assertIn("Tick this box to continue.", body)
        self.assertIn('value="aunt@example.com"', body)
        self.assertFalse(PaymentAttempt.objects.exists())
        self.assertFalse(TermsAcceptance.objects.exists())

    @override_settings(TRANSACTIONAL_EMAIL_ENABLED=True)
    def test_the_page_records_the_payer_and_hands_off(self):
        response = Client(enforce_csrf_checks=True).post(
            self.page,
            {"provider": "stripe", "email": "aunt@example.com", "lang": "fr", "accept_terms": "1"},
            secure=True,
            HTTP_ORIGIN="null",
        )

        self.assertEqual(response.status_code, 302)
        row = TermsAcceptance.objects.get()
        self.assertEqual(
            (row.guest_link_id, row.guest_email, row.language),
            (self.link.pk, "aunt@example.com", "fr"),
        )


class RecipientNoticeTests(TestCase):
    def test_the_delivery_code_email_links_the_privacy_notice_in_each_language(self):
        for language, words in (("en", "Privacy notice"), ("fr", "confidentialité"), ("ar", "الخصوصية")):
            with self.subTest(language=language), translation.override(language):
                footnote = _recipient_delivery_code({}, "123456").footnote
                self.assertIn("https://wassla.eu/privacy", footnote)
                self.assertIn(words, footnote)
