"""The Stripe Connect adapter's HTTP contract, in isolation.

Every test here drives a fake transport, so nothing reaches Stripe. What is
asserted is exactly the boundary H0 fixed: which headers go out, which
parameters go out, what comes back as a safe projection, and what happens on
each failure shape. The last class asserts which provider paths H0 selected
and, just as importantly, which ones must never appear.
"""

from __future__ import annotations

import json
import re
from pathlib import Path
from urllib.parse import parse_qs

import pytest
import requests
from django.test import override_settings

from apps.finance.providers.base import (
    ProviderCheckoutRejected,
    ProviderError,
    ProviderNotConfigured,
    ProviderUnavailable,
)
from apps.finance.providers.stripe_connect import (
    DEFAULT_CONNECT_API_VERSION,
    ConnectPlatformMismatch,
    StripeConnectGateway,
)

PLATFORM = "acct_1TESTplatform"

CONNECT_SETTINGS = dict(
    STRIPE_SECRET_KEY="sk_test_adapter",
    STRIPE_CONNECT_PLATFORM_ACCOUNT_ID=PLATFORM,
    STRIPE_CONNECT_API_VERSION="2026-03-25.dahlia",
    STRIPE_CONNECT_EXPECTED_MODE="test",
    STRIPE_CONNECT_ENABLED=True,
    STRIPE_CONNECT_ALLOWED_COUNTRIES=["FR"],
)


class FakeResponse:
    def __init__(self, status_code=200, body=None, *, text=None, request_id="req_1"):
        self.status_code = status_code
        self._body = body
        self._text = text
        self.headers = {"Request-Id": request_id}

    def json(self):
        if self._text is not None:
            raise ValueError("not json")
        return self._body


class FakeSession:
    """Records every outbound call and replays a scripted answer."""

    def __init__(self, *answers):
        self.answers = list(answers)
        self.calls = []

    def request(self, method, url, *, headers, data, timeout):
        self.calls.append(
            {
                "method": method,
                "url": url,
                "headers": headers,
                "data": parse_qs(data, keep_blank_values=True),
                "timeout": timeout,
            }
        )
        answer = self.answers.pop(0) if self.answers else FakeResponse()
        if isinstance(answer, Exception):
            raise answer
        return answer


def account_body(**overrides):
    body = {
        "id": "acct_1TESTconnected",
        "object": "account",
        "livemode": False,
        "country": "FR",
        "default_currency": "eur",
        "details_submitted": False,
        "payouts_enabled": False,
        "charges_enabled": False,
        "capabilities": {"transfers": "pending"},
        "controller": {
            "type": "application",
            "is_controller": True,
            "losses": {"payments": "application"},
            "requirement_collection": "application",
            "fees": {"payer": "application"},
            "stripe_dashboard": {"type": "none"},
        },
        "requirements": {
            "currently_due": ["external_account"],
            "past_due": [],
            "pending_verification": [],
            "disabled_reason": "requirements.past_due",
            "current_deadline": None,
            "errors": [
                {
                    "requirement": "individual.first_name",
                    "code": "invalid_value_other",
                    "reason": "The name Jean Dupont could not be verified",
                }
            ],
        },
        "future_requirements": {
            "currently_due": [],
            "past_due": [],
            "current_deadline": None,
        },
        "settings": {"payouts": {"schedule": {"interval": "manual", "delay_days": 2}}},
        "external_accounts": {"object": "list", "data": []},
        "metadata": {"shiptrip_method": "method-uuid"},
    }
    body.update(overrides)
    return body


def gateway(*answers):
    return StripeConnectGateway(
        secret_key="sk_test_adapter",
        api_base="https://api.stripe.test",
        api_version="2026-03-25.dahlia",
        platform_account_id=PLATFORM,
        timeout_seconds=7,
        session=FakeSession(*answers),
    )


class TestTransport:
    def test_every_request_pins_the_configured_api_version(self):
        client = gateway(FakeResponse(body={"id": PLATFORM, "country": "FR"}))
        client.platform_identity()
        assert client._session.calls[0]["headers"]["Stripe-Version"] == (
            "2026-03-25.dahlia"
        )

    def test_the_pinned_default_is_h0s_version(self):
        with override_settings(**CONNECT_SETTINGS):
            assert DEFAULT_CONNECT_API_VERSION == "2026-03-25.dahlia"

    def test_an_empty_configured_version_falls_back_to_the_pin_not_the_account(self):
        client = StripeConnectGateway(
            secret_key="sk_test_adapter",
            api_version="",
            platform_account_id=PLATFORM,
            session=FakeSession(FakeResponse(body={"id": PLATFORM})),
        )
        client.platform_identity()
        assert client._session.calls[0]["headers"]["Stripe-Version"] == (
            DEFAULT_CONNECT_API_VERSION
        )

    def test_the_finite_timeout_is_passed_to_every_call(self):
        client = gateway(FakeResponse(body=account_body()))
        client.retrieve_account("acct_1TESTconnected")
        assert client._session.calls[0]["timeout"] == 7

    def test_the_request_id_is_captured_and_the_secret_is_not_returned(self):
        client = gateway(FakeResponse(body=account_body(), request_id="req_abc"))
        snapshot = client.retrieve_account("acct_1TESTconnected")
        assert snapshot.request_id == "req_abc"
        assert "sk_test_adapter" not in json.dumps(
            {
                "country": snapshot.country,
                "requirements": snapshot.requirement_codes,
                "controller": snapshot.controller,
            }
        )

    def test_nothing_logs_the_secret_key(self, caplog):
        client = gateway(requests.ConnectionError("boom"))
        with caplog.at_level("WARNING"), pytest.raises(ProviderUnavailable):
            client.retrieve_account("acct_1TESTconnected")
        assert "sk_test_adapter" not in caplog.text

    def test_an_unconfigured_platform_refuses_before_any_call(self):
        client = StripeConnectGateway(
            secret_key="sk_test_adapter",
            platform_account_id="",
            session=FakeSession(FakeResponse(body={})),
        )
        with pytest.raises(ProviderNotConfigured):
            client.retrieve_account("acct_x")
        assert client._session.calls == []


class TestAccountScope:
    """Scope is always the caller's decision, never inferred from the path."""

    def test_h2_operations_are_platform_scoped_and_send_no_account_header(self):
        client = gateway(
            FakeResponse(body=account_body()),
            FakeResponse(body={"object": "account_session", "client_secret": "accs_secret_x"}),
        )
        client.retrieve_account("acct_1TESTconnected")
        client.create_setup_form_session(account_id="acct_1TESTconnected")
        for call in client._session.calls:
            assert "Stripe-Account" not in call["headers"]

    def test_an_explicit_scope_is_sent_verbatim_when_a_caller_asks_for_one(self):
        client = gateway(FakeResponse(body={"object": "balance"}))
        client._request(
            "GET", "/v1/some/connected/read", stripe_account="acct_1TESTconnected"
        )
        assert client._session.calls[0]["headers"]["Stripe-Account"] == (
            "acct_1TESTconnected"
        )


class TestCheckoutAdapterIsolation:
    """The Sender rail keeps its own version and its own behaviour.

    H2 adds a payout capability beside Checkout; it does not re-version it. A
    change to `STRIPE_CONNECT_API_VERSION` must be invisible to the Checkout
    adapter, or one payout decision would silently re-version every payment.
    """

    def test_the_checkout_adapter_does_not_read_the_connect_version(self):
        from apps.finance.providers.stripe import StripeGateway

        with override_settings(**{**CONNECT_SETTINGS, "STRIPE_API_VERSION": ""}):
            assert StripeGateway().api_version == ""
            assert StripeConnectGateway().api_version == "2026-03-25.dahlia"

    def test_the_checkout_adapter_has_no_connect_account_surface(self):
        from apps.finance.providers.stripe import StripeGateway

        for name in ("create_account", "create_setup_form_session", "create_login_link"):
            assert not hasattr(StripeGateway, name)

    def test_a_checkout_session_is_eur_with_adaptive_pricing_off_by_default(self):
        from apps.finance.providers.base import CheckoutRequest
        from apps.finance.providers.stripe import StripeGateway

        session = FakeSession(
            FakeResponse(body={"id": "cs_1", "url": "https://pay.test/x"})
        )
        StripeGateway(
            secret_key="sk_test_x",
            webhook_secret="whsec_x",
            publishable_key="pk_test_x",
            api_base="https://api.stripe.test",
            session=session,
        ).create_checkout(
            CheckoutRequest(
                reference="ref",
                amount_minor=6000,
                currency="EUR",
                amount_exponent=2,
                idempotency_key="idem",
                success_url="https://s",
                failure_url="https://f",
                webhook_url="https://w",
                description="Wassla delivery",
                card_page_url="https://pay.test/pay/card/1.sig",
            )
        )
        data = session.calls[0]["data"]
        assert data["line_items[0][price_data][currency]"] == ["eur"]
        assert data["adaptive_pricing[enabled]"] == ["false"]


class TestPlatformIdentity:
    def test_a_matching_platform_is_accepted_with_its_country_and_currency(self):
        client = gateway(
            FakeResponse(
                body={"id": PLATFORM, "country": "FR", "default_currency": "eur"}
            )
        )
        identity = client.platform_identity()
        assert identity.account_id == PLATFORM
        assert (identity.country, identity.default_currency) == ("FR", "eur")
        assert identity.mode == "test"

    def test_a_different_platform_account_is_a_stop_condition(self):
        client = gateway(FakeResponse(body={"id": "acct_someone_else"}))
        with pytest.raises(ConnectPlatformMismatch):
            client.platform_identity()


class TestAccountCreation:
    def _create(self, country="fr"):
        client = gateway(FakeResponse(body=account_body()))
        client.create_account(
            country=country,
            account_token="ct_1TESTaccounttoken",
            idempotency_key="acct_create:key",
            metadata={"shiptrip_method": "method-uuid"},
        )
        return client._session.calls[0]

    def test_the_controller_hash_is_inside_wassla_configuration(self):
        call = self._create()
        assert call["data"]["controller[stripe_dashboard][type]"] == ["none"]
        assert call["data"]["controller[requirement_collection]"] == ["application"]
        assert call["data"]["controller[fees][payer]"] == ["application"]
        assert call["data"]["controller[losses][payments]"] == ["application"]

    def test_the_deprecated_type_shorthand_is_never_sent(self):
        assert "type" not in self._create()["data"]

    @pytest.mark.parametrize("country", ["FR", "DE", "ES", "PT", "BE", "NL", "IT", "GB", "CH"])
    def test_european_and_uk_and_ch_accounts_request_only_transfers_without_mcc(self, country):
        data = self._create(country=country)["data"]
        assert data["capabilities[transfers][requested]"] == ["true"]
        assert not [key for key in data if "card_payments" in key]
        assert "business_profile[mcc]" not in data

    @pytest.mark.parametrize("country", ["US", "CA"])
    def test_us_and_ca_accounts_request_transfers_card_payments_and_courier_mcc(self, country):
        data = self._create(country=country)["data"]
        assert data["capabilities[transfers][requested]"] == ["true"]
        assert data["capabilities[card_payments][requested]"] == ["true"]
        assert data["business_profile[mcc]"] == ["4215"]

    def test_country_currency_and_account_token_are_explicit_and_business_type_is_in_token(self):
        data = self._create()["data"]
        assert data["country"] == ["FR"]
        assert data["default_currency"] == ["eur"]
        assert data["account_token"] == ["ct_1TESTaccounttoken"]
        assert "business_type" not in data

    @pytest.mark.parametrize("bad_token", ["", "   ", "tok_wrong", "ct_", "ct_bad!char", "ct_" + "a" * 201])
    def test_an_invalid_account_token_is_refused_before_stripe(self, bad_token):
        client = gateway(FakeResponse(body=account_body()))
        with pytest.raises(ProviderError):
            client.create_account(
                country="FR",
                account_token=bad_token,
                idempotency_key="k",
                metadata={},
            )
        assert client._session.calls == []

    @pytest.mark.parametrize(
        ("country", "currency"), [("gb", "gbp"), ("US", "usd"), ("ca", "cad"), ("ch", "chf"), ("PT", "eur")]
    )
    def test_the_default_currency_follows_the_country(self, country, currency):
        client = gateway(FakeResponse(body=account_body()))
        client.create_account(
            country=country,
            account_token="ct_1TESTaccounttoken",
            idempotency_key="k",
            metadata={},
        )
        assert client._session.calls[0]["data"]["default_currency"] == [currency]

    def test_a_country_without_a_payout_currency_is_refused_before_stripe(self):
        client = gateway(FakeResponse(body=account_body()))
        with pytest.raises(ProviderError):
            client.create_account(
                country="MA",
                account_token="ct_1TESTaccounttoken",
                idempotency_key="k",
                metadata={},
            )
        assert client._session.calls == []

    def test_the_idempotency_key_is_sent_as_a_header(self):
        assert self._create()["headers"]["Idempotency-Key"] == "acct_create:key"

    def test_metadata_carries_only_opaque_internal_references(self):
        data = self._create()["data"]
        assert data["metadata[shiptrip_method]"] == ["method-uuid"]
        assert not [key for key in data if "email" in key or "name" in key]


class TestSnapshot:
    def test_requirement_error_codes_are_projected_without_prose(self):
        client = gateway(FakeResponse(body=account_body()))
        snapshot = client.retrieve_account("acct_1TESTconnected")
        assert snapshot.requirement_codes == ["external_account"]
        assert snapshot.requirement_errors == [
            {"requirement": "individual.first_name", "code": "invalid_value_other"}
        ]
        assert "Jean Dupont" not in json.dumps(
            [
                snapshot.requirement_codes,
                snapshot.past_due_codes,
                snapshot.pending_verification_codes,
                snapshot.requirement_errors,
                snapshot.future_requirement_codes,
                snapshot.disabled_reason,
            ]
        )

    def test_future_requirements_and_deadline_are_projected(self):
        body = account_body(
            future_requirements={
                "currently_due": ["individual.verification.document"],
                "past_due": ["individual.address.line1"],
                "current_deadline": 1800000000,
            }
        )
        snapshot = gateway(FakeResponse(body=body)).retrieve_account("acct_x")
        assert snapshot.future_requirement_codes == [
            "individual.verification.document",
            "individual.address.line1",
        ]
        assert snapshot.future_current_deadline == 1800000000

    def test_a_eur_bank_yields_its_id_and_nothing_else_about_it(self):
        body = account_body(
            external_accounts={
                "object": "list",
                "data": [
                    {
                        "id": "ba_1TESTbank",
                        "object": "bank_account",
                        "currency": "eur",
                        "default_for_currency": True,
                        "status": "new",
                        "account_holder_name": "Jean Dupont",
                        "last4": "3000",
                        "routing_number": "30003",
                    }
                ],
            }
        )
        snapshot = gateway(FakeResponse(body=body)).retrieve_account("acct_x")
        assert snapshot.eur_bank_present is True
        assert snapshot.eur_bank_account_id == "ba_1TESTbank"
        # The whole projection, rendered: the holder's name, the last four and
        # the routing number were in the response and are in none of it.
        rendered = json.dumps(
            {
                field: getattr(snapshot, field)
                for field in snapshot.__slots__
                if field != "metadata"
            },
            default=str,
        )
        for leaked in ("Dupont", "3000", "30003"):
            assert leaked not in rendered

    def test_a_debit_card_is_not_a_eur_bank_destination(self):
        body = account_body(
            external_accounts={
                "object": "list",
                "data": [
                    {"id": "card_1", "object": "card", "currency": "eur"},
                ],
            }
        )
        snapshot = gateway(FakeResponse(body=body)).retrieve_account("acct_x")
        assert snapshot.eur_bank_present is False
        assert snapshot.eur_bank_account_id == ""

    def test_a_non_eur_bank_is_not_an_eligible_destination(self):
        body = account_body(
            external_accounts={
                "object": "list",
                "data": [
                    {
                        "id": "ba_usd",
                        "object": "bank_account",
                        "currency": "usd",
                        "status": "new",
                    }
                ],
            }
        )
        snapshot = gateway(FakeResponse(body=body)).retrieve_account("acct_x")
        assert snapshot.eur_bank_present is False

    def test_the_default_for_currency_bank_wins_over_a_second_one(self):
        body = account_body(
            external_accounts={
                "object": "list",
                "data": [
                    {
                        "id": "ba_secondary",
                        "object": "bank_account",
                        "currency": "eur",
                        "status": "new",
                    },
                    {
                        "id": "ba_default",
                        "object": "bank_account",
                        "currency": "eur",
                        "status": "new",
                        "default_for_currency": True,
                    },
                ],
            }
        )
        snapshot = gateway(FakeResponse(body=body)).retrieve_account("acct_x")
        assert snapshot.eur_bank_account_id == "ba_default"

    def test_an_errored_bank_is_not_counted_as_present(self):
        body = account_body(
            external_accounts={
                "object": "list",
                "data": [
                    {
                        "id": "ba_bad",
                        "object": "bank_account",
                        "currency": "eur",
                        "status": "errored",
                    }
                ],
            }
        )
        assert gateway(FakeResponse(body=body)).retrieve_account("a").eur_bank_present is False

    def test_a_body_that_is_not_an_account_is_refused(self):
        with pytest.raises(ProviderError):
            gateway(FakeResponse(body={"id": "cus_notanaccount"})).retrieve_account("a")

    def test_livemode_is_carried_through_rather_than_assumed(self):
        snapshot = gateway(
            FakeResponse(body=account_body(livemode=True))
        ).retrieve_account("a")
        assert snapshot.livemode is True
        missing = gateway(
            FakeResponse(body={k: v for k, v in account_body().items() if k != "livemode"})
        ).retrieve_account("a")
        assert missing.livemode is None


class TestHostedLinks:
    def test_the_setup_form_session_opens_onboarding_with_auth_disabled(self):
        client = gateway(
            FakeResponse(body={"object": "account_session", "client_secret": "accs_secret_x"})
        )
        session = client.create_setup_form_session(
            account_id="acct_1TESTconnected",
            component="account_onboarding",
            collect_external_account=True,
        )
        call = client._session.calls[0]
        assert call["url"].endswith("/v1/account_sessions")
        assert call["data"] == {
            "account": ["acct_1TESTconnected"],
            "components[account_onboarding][enabled]": ["true"],
            "components[account_onboarding][features][disable_stripe_user_authentication]": ["true"],
            "components[account_onboarding][features][external_account_collection]": ["true"],
        }
        assert session.client_secret == "accs_secret_x"
        assert "accs_secret_x" not in repr(session)

    def test_the_setup_form_session_supports_management_and_bank_collection_off(self):
        client = gateway(
            FakeResponse(body={"object": "account_session", "client_secret": "accs_secret_1"}),
            FakeResponse(body={"object": "account_session", "client_secret": "accs_secret_2"}),
        )
        client.create_setup_form_session(
            account_id="acct_1TESTconnected",
            component="account_onboarding",
            collect_external_account=False,
        )
        client.create_setup_form_session(
            account_id="acct_1TESTconnected",
            component="account_management",
            collect_external_account=True,
        )
        assert client._session.calls[0]["data"] == {
            "account": ["acct_1TESTconnected"],
            "components[account_onboarding][enabled]": ["true"],
            "components[account_onboarding][features][disable_stripe_user_authentication]": ["true"],
            "components[account_onboarding][features][external_account_collection]": ["false"],
        }
        assert client._session.calls[1]["data"] == {
            "account": ["acct_1TESTconnected"],
            "components[account_management][enabled]": ["true"],
            "components[account_management][features][disable_stripe_user_authentication]": ["true"],
            "components[account_management][features][external_account_collection]": ["true"],
        }

    def test_an_unknown_session_component_is_refused_before_stripe(self):
        client = gateway(FakeResponse(body={"client_secret": "accs_secret_x"}))
        with pytest.raises(ProviderError):
            client.create_setup_form_session(account_id="acct_1", component="payouts")
        assert client._session.calls == []

    @pytest.mark.parametrize("secret", [None, "", 7])
    def test_a_setup_form_session_without_a_secret_is_refused(self, secret):
        client = gateway(FakeResponse(body={"client_secret": secret}))
        with pytest.raises(ProviderError):
            client.create_setup_form_session(account_id="a")

    def test_no_express_login_link_surface_exists(self):
        import apps.finance.providers.stripe_connect as module

        assert not hasattr(StripeConnectGateway, "create_login_link")
        assert not hasattr(module, "HostedLink")
        assert "/login_links" not in Path(module.__file__).read_text(encoding="utf-8")


class TestSchedule:
    def test_manual_is_sent_as_the_documented_v1_settings_path(self):
        client = gateway(FakeResponse(body=account_body()))
        client.set_payout_schedule(account_id="acct_1TESTconnected", interval="manual")
        data = client._session.calls[0]["data"]
        assert data["settings[payouts][schedule][interval]"] == ["manual"]
        assert client._session.calls[0]["method"] == "POST"

    def test_an_unsupported_interval_never_reaches_the_provider(self):
        client = gateway(FakeResponse(body=account_body()))
        with pytest.raises(ProviderError):
            client.set_payout_schedule(account_id="a", interval="instant")
        assert client._session.calls == []


class TestRecoverySearch:
    """F1 F-C3: the search reads every page of the accounts created in its window."""

    def _page(self, *entries, more=False):
        return FakeResponse(body={"object": "list", "data": list(entries), "has_more": more})

    def _search(self, client):
        return client.find_account_by_metadata(
            key="shiptrip_operation", value="op-1", created_gte=100, created_lte=200)

    def test_an_empty_listing_is_complete_and_holds_no_match(self):
        client = gateway(self._page())
        assert self._search(client) == []
        assert len(client._session.calls) == 1
        query = client._session.calls[0]["url"]
        assert "created%5Bgte%5D=100" in query and "created%5Blte%5D=200" in query
        assert "limit=100" in query and "starting_after" not in query

    def test_a_match_on_the_second_page_is_found(self):
        client = gateway(
            self._page(account_body(id="acct_other", metadata={"shiptrip_operation": "op-0"}),
                       more=True),
            self._page(account_body(metadata={"shiptrip_operation": "op-1"})),
        )
        found = self._search(client)
        assert [account.account_id for account in found] == ["acct_1TESTconnected"]
        assert "starting_after=acct_other" in client._session.calls[1]["url"]

    def test_no_match_on_a_complete_listing_is_an_empty_answer(self):
        client = gateway(
            self._page(account_body(id="acct_a", metadata={}), more=True),
            self._page(account_body(id="acct_b", metadata={"shiptrip_operation": "op-2"})),
        )
        assert self._search(client) == []
        assert len(client._session.calls) == 2

    def test_two_matches_are_both_returned_never_one_picked(self):
        client = gateway(self._page(
            account_body(id="acct_a", metadata={"shiptrip_operation": "op-1"}),
            account_body(id="acct_b", metadata={"shiptrip_operation": "op-1"}),
        ))
        assert [account.account_id for account in self._search(client)] == ["acct_a", "acct_b"]

    def test_an_error_on_the_second_page_is_an_error_not_a_miss(self):
        client = gateway(
            self._page(account_body(id="acct_a", metadata={}), more=True),
            FakeResponse(status_code=500, body={"error": {"type": "api_error"}}),
        )
        with pytest.raises(ProviderUnavailable):
            self._search(client)

    def test_a_listing_longer_than_twenty_pages_is_not_complete(self):
        from apps.finance.providers.stripe_connect import MAX_LISTING_PAGES

        pages = [self._page(account_body(id=f"acct_{n}", metadata={}), more=True)
                 for n in range(MAX_LISTING_PAGES)]
        client = gateway(*pages)
        assert self._search(client) is None
        assert len(client._session.calls) == MAX_LISTING_PAGES == 20

    @pytest.mark.parametrize("body", [
        {"object": "list", "data": None},
        {"object": "list", "data": ["acct_a"]},
        {"object": "list", "data": [], "has_more": True},
        {"object": "list", "data": []},
    ], ids=["no_list", "not_objects", "more_without_cursor", "no_has_more"])
    def test_a_malformed_page_is_an_error_not_a_miss(self, body):
        with pytest.raises(ProviderUnavailable):
            self._search(gateway(FakeResponse(body=body)))


class TestFailures:
    def test_a_conflicting_idempotent_request_keeps_the_original_identity(self):
        with pytest.raises(ProviderUnavailable):
            gateway(FakeResponse(
                status_code=400,
                body={"error": {"type": "idempotency_error"}},
            )).create_account(
                country="FR",
                account_token="ct_1TESTaccounttoken",
                idempotency_key="k",
                metadata={},
            )

    @pytest.mark.parametrize("status", [400, 409])
    def test_an_in_progress_idempotent_request_is_not_a_definite_rejection(self, status):
        with pytest.raises(ProviderUnavailable):
            gateway(FakeResponse(
                status_code=status,
                body={"error": {"code": "idempotency_key_in_use"}},
            )).create_account(
                country="FR",
                account_token="ct_1TESTaccounttoken",
                idempotency_key="k",
                metadata={},
            )

    def test_a_malformed_non_json_response_is_unavailable(self):
        with pytest.raises(ProviderUnavailable):
            gateway(FakeResponse(text="<html>502</html>")).retrieve_account("a")

    def test_a_non_object_json_response_is_unavailable(self):
        with pytest.raises(ProviderUnavailable):
            gateway(FakeResponse(body=["not", "an", "object"])).retrieve_account("a")

    def test_a_4xx_is_a_definite_rejection_carrying_the_provider_code(self):
        with pytest.raises(ProviderCheckoutRejected) as caught:
            gateway(
                FakeResponse(
                    status_code=400,
                    body={"error": {"code": "country_unsupported", "message": "no"}},
                )
            ).create_account(
                country="FR",
                account_token="ct_1TESTaccounttoken",
                idempotency_key="k",
                metadata={},
            )
        assert caught.value.provider_code == "country_unsupported"

    def test_a_401_is_a_configuration_fact_not_a_transient_one(self):
        with pytest.raises(ProviderNotConfigured):
            gateway(FakeResponse(status_code=401, body={"error": {}})).retrieve_account(
                "a"
            )

    def test_a_5xx_is_retryable(self):
        with pytest.raises(ProviderUnavailable):
            gateway(FakeResponse(status_code=503, body={})).retrieve_account("a")

    def test_a_429_is_retryable(self):
        with pytest.raises(ProviderUnavailable) as caught:
            gateway(FakeResponse(status_code=429, body={})).retrieve_account("a")
        assert caught.value.provider_code == "429"

    def test_a_network_timeout_is_unavailable_not_failed(self):
        with pytest.raises(ProviderUnavailable):
            gateway(requests.Timeout("timed out")).retrieve_account("a")


class TestExecutionSurfaceBoundary:
    """What the adapter may and may not contain, now that H3 exists.

    H2 asserted the module had no money-moving path at all. H3 added exactly
    four — Transfer, bank Payout, payout cancel, transfer reversal — so that
    blanket assertion is gone and a narrower one replaces it: the paths H0 did
    **not** select must still be absent, and no caller may hand this adapter a
    business-profile URL for a Traveler who has no website.
    """

    SOURCE = Path(
        __import__("apps.finance.providers.stripe_connect", fromlist=["__file__"]).__file__
    ).read_text(encoding="utf-8")

    #: Comments and docstrings explain *why* a parameter is not sent, so they
    #: legitimately name it. Only what the module can actually put on the wire
    #: is searched.
    WIRE = "\n".join(
        line.split("#", 1)[0]
        for line in SOURCE.splitlines()
        if not line.strip().startswith(("#", "*", '"""', "'''"))
    )

    @pytest.mark.parametrize(
        "forbidden",
        [
            # Not selected by H0 and never to be reached by accident.
            "/v1/topups",
            '"application_fee_amount"',
            '"on_behalf_of"',
            '"transfer_data"',
            "business_profile[url]",
        ],
    )
    def test_an_unselected_provider_path_never_appears(self, forbidden):
        assert forbidden not in self.WIRE

    def test_instant_payouts_are_refused_rather_than_offered(self):
        # `instant` appears in the module only as the value the bank-payout call
        # refuses, never as one it sends.
        assert 'method: str = "standard"' in self.SOURCE
        assert 'if method != "standard"' in self.SOURCE

    def test_the_four_selected_execution_paths_exist(self):
        names = set(re.findall(r"\n    def (\w+)", self.SOURCE))
        assert {
            "create_transfer",
            "create_bank_payout",
            "cancel_bank_payout",
            "reverse_transfer",
        } <= names
        assert "set_payout_schedule" in names

    def test_a_transfer_refuses_a_payment_intent_as_its_source(self):
        client = gateway(FakeResponse(body={"id": "tr_1"}))
        with pytest.raises(ProviderError):
            client.create_transfer(
                amount_minor=6000,
                destination="acct_1TESTconnected",
                source_transaction="pi_not_a_charge",
                transfer_group="g",
                idempotency_key="k",
                metadata={},
            )

    def test_a_transfer_refuses_a_non_positive_amount(self):
        client = gateway(FakeResponse(body={"id": "tr_1"}))
        with pytest.raises(ProviderError):
            client.create_transfer(
                amount_minor=0,
                destination="acct_1TESTconnected",
                source_transaction="ch_1",
                transfer_group="g",
                idempotency_key="k",
                metadata={},
            )

    def test_a_bank_payout_requires_connected_account_scope(self):
        client = gateway(FakeResponse(body={"id": "po_1"}))
        with pytest.raises(ProviderError):
            client.create_bank_payout(
                account_id="",
                amount_minor=6000,
                destination="ba_1",
                idempotency_key="k",
                metadata={},
            )

    def test_a_bank_payout_refuses_instant(self):
        client = gateway(FakeResponse(body={"id": "po_1"}))
        with pytest.raises(ProviderError):
            client.create_bank_payout(
                account_id="acct_1TESTconnected",
                amount_minor=6000,
                destination="ba_1",
                idempotency_key="k",
                metadata={},
                method="instant",
            )
