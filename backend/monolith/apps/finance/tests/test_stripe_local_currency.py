"""Stripe payouts to UK, US and Canadian accounts, paid in their own currency.

Transfers always leave the platform in euros and are discharged against the
euro ledger. Stripe converts each one on arrival in a pound, dollar or
Canadian-dollar account; the bank payout pays exactly what arrived, in that
currency, and nothing that does not add up is ever paid.
"""

from __future__ import annotations

import pytest
from django.test import override_settings

from apps.finance import ledger
from apps.finance.models import (
    FinanceHold,
    LedgerAccount,
    StripeDisbursement,
)
from apps.finance.payout_accounts import evaluate_readiness
from apps.finance.payout_execution import PayoutBlocked, PayoutDeferred, execute_payout
from apps.finance.payout_reconciliation import reconcile_payout
from apps.finance.providers.stripe_connect import (
    TransferArrivalSnapshot,
    _payout_bank,
    payout_currency,
)

from .payout_execution_harness import (
    BANK,
    CONNECTED,
    H3_SETTINGS,
    FakeConnect,
    authorise_auto_stripe,
    build_stripe_payout,
)

pytestmark = pytest.mark.django_db

COUNTRIES = ["FR", "PT", "GB", "US", "CA", "CH"]


@pytest.fixture
def h3():
    with override_settings(**{**H3_SETTINGS, "STRIPE_CONNECT_ALLOWED_COUNTRIES": COUNTRIES}):
        authorise_auto_stripe(True)
        yield


def drive(payout, gateway, *, times=1):
    for _ in range(times):
        execute_payout(payout.pk, gateway=gateway)
    payout.refresh_from_db()


def deal_balances(deal_id):
    return {
        account: ledger.deal_balance(deal_id, account)
        for account in (
            LedgerAccount.TRAVELER_PAYABLE,
            LedgerAccount.CONNECT_FUNDS,
            LedgerAccount.PAYOUT_IN_TRANSIT,
        )
    }


class TestCurrencies:
    @pytest.mark.parametrize(
        ("country", "currency"),
        [("FR", "eur"), ("DE", "eur"), ("ES", "eur"), ("PT", "eur"),
         ("BE", "eur"), ("NL", "eur"), ("IT", "eur"),
         ("GB", "gbp"), ("US", "usd"), ("CA", "cad"), ("CH", "chf"),
         ("DZ", ""), ("MA", ""), ("", "")],
    )
    def test_each_country_has_one_payout_currency(self, country, currency):
        assert payout_currency(country) == currency

    def test_the_bank_must_be_in_the_account_currency(self):
        def body(country, *banks):
            return {
                "country": country,
                "external_accounts": {"data": [
                    {"object": "bank_account", "id": f"ba_{code}", "currency": code}
                    for code in banks
                ]},
            }

        assert _payout_bank(body("GB", "eur", "gbp"))[:2] == ("ba_gbp", True)
        assert _payout_bank(body("GB", "eur"))[1] is False
        assert _payout_bank(body("US", "usd"))[:2] == ("ba_usd", True)
        assert _payout_bank(body("FR", "gbp"))[1] is False
        assert _payout_bank(body("DZ", "eur"))[1] is False


class TestReadiness:
    def test_a_pound_account_is_ready(self, h3):
        _, _, account, _ = build_stripe_payout(prefix="lc-ready", country="GB")
        assert evaluate_readiness(account).ready

    def test_a_pound_account_in_euros_is_not(self, h3):
        _, _, account, _ = build_stripe_payout(prefix="lc-eur", country="GB")
        account.default_currency = "eur"
        account.save(update_fields=["default_currency"])
        verdict = evaluate_readiness(account)
        assert not verdict.ready and verdict.reason == "default_currency_unexpected"


class TestPoundPayout:
    def test_transfer_in_euros_bank_payout_in_pounds_then_paid(self, h3):
        _, payout, _, _ = build_stripe_payout(prefix="lc-gb", country="GB")
        gateway = FakeConnect(currency="GBP", arrival_rate=0.85, balance_available=5100)

        drive(payout, gateway)
        transfer = gateway.names("create_transfer")[0]
        assert transfer.kwargs["amount_minor"] == 6000

        drive(payout, gateway)
        created = gateway.names("create_bank_payout")[0].kwargs
        assert created["currency"] == "gbp"
        assert created["amount_minor"] == 5100
        assert created["account_id"] == CONNECTED and created["destination"] == BANK
        balance = gateway.names("retrieve_balance")[0].kwargs
        assert balance["currency"] == "gbp"
        disbursement = StripeDisbursement.objects.get()
        assert (disbursement.currency, disbursement.amount_minor) == ("GBP", 5100)
        assert disbursement.allocations.get().amount_eur_cents == 6000

        gateway.payout_status = "paid"
        reconcile_payout(payout.pk, gateway=gateway)
        payout.refresh_from_db()
        assert payout.status == "paid"
        # The ledger stays in euros: the traveler's euro payable is discharged.
        final = deal_balances(payout.deal_id)
        assert final[LedgerAccount.TRAVELER_PAYABLE] == 0
        assert final[LedgerAccount.PAYOUT_IN_TRANSIT] == 0
        assert final[LedgerAccount.CONNECT_FUNDS] == 0

    def test_it_waits_until_the_pounds_are_available(self, h3):
        _, payout, _, _ = build_stripe_payout(prefix="lc-wait", country="GB")
        gateway = FakeConnect(currency="GBP", arrival_rate=0.85, balance_available=5099)
        drive(payout, gateway)
        with pytest.raises(PayoutDeferred):
            drive(payout, gateway)
        payout.refresh_from_db()
        assert gateway.names("create_bank_payout") == []
        assert payout.status == "processing"

    @pytest.mark.parametrize("problem", ["currency", "account", "zero", "livemode"])
    def test_an_arrival_that_does_not_add_up_holds_the_payout(self, h3, problem):
        _, payout, _, _ = build_stripe_payout(prefix=f"lc-{problem}", country="US")
        gateway = FakeConnect(currency="USD", arrival_rate=1.1, balance_available=10_000)
        drive(payout, gateway)
        payment = next(iter(gateway.transfers.values())).destination_payment
        good = TransferArrivalSnapshot(
            payment_id=payment, account_id=CONNECTED, currency="USD", net_minor=6600,
            livemode=False,
        )
        gateway.arrival_override[payment] = {
            "currency": good.__class__(**{**_fields(good), "currency": "EUR"}),
            "account": good.__class__(**{**_fields(good), "account_id": "acct_other"}),
            "zero": good.__class__(**{**_fields(good), "net_minor": 0}),
            "livemode": good.__class__(**{**_fields(good), "livemode": True}),
        }[problem]
        with pytest.raises(PayoutBlocked):
            drive(payout, gateway)
        assert gateway.names("create_bank_payout") == []
        assert FinanceHold.objects.filter(
            payout=payout, reason_code="transfer_arrival_mismatch", cleared_at__isnull=True
        ).exists()

    def test_a_euro_account_reads_no_conversion(self, h3):
        _, payout, _, _ = build_stripe_payout(prefix="lc-pt", country="PT")
        gateway = FakeConnect()
        drive(payout, gateway, times=2)
        assert gateway.names("retrieve_transfer_arrival") == []
        created = gateway.names("create_bank_payout")[0].kwargs
        assert (created["currency"], created["amount_minor"]) == ("eur", 6000)

    def test_a_returned_pound_payout_matches_a_pound_disbursement(self, h3):
        _, payout, _, _ = build_stripe_payout(prefix="lc-cad", country="CA")
        gateway = FakeConnect(currency="CAD", arrival_rate=1.5, balance_available=9000)
        drive(payout, gateway, times=2)
        disbursement = StripeDisbursement.objects.get()
        assert (disbursement.currency, disbursement.amount_minor) == ("CAD", 9000)
        gateway.payout_status = "failed"
        reconcile_payout(payout.pk, gateway=gateway)
        disbursement.refresh_from_db()
        assert disbursement.status == StripeDisbursement.Status.FAILED

    def test_a_swiss_account_is_paid_the_francs_that_arrived(self, h3):
        _, payout, _, _ = build_stripe_payout(prefix="lc-chf", country="CH")
        gateway = FakeConnect(currency="CHF", arrival_rate=0.95, balance_available=5700)
        drive(payout, gateway, times=2)
        created = gateway.names("create_bank_payout")[0].kwargs
        assert (created["currency"], created["amount_minor"]) == ("chf", 5700)
        disbursement = StripeDisbursement.objects.get()
        assert (disbursement.currency, disbursement.amount_minor) == ("CHF", 5700)


class TestUnexpectedNonEuroBankPayoutHold:
    def test_unexpected_gbp_payout_is_stored_in_gbp_not_eur_and_shown_to_staff(
        self, h3, monkeypatch
    ):
        from django.test import Client
        from django.urls import reverse

        import apps.finance.payout_provider_events as provider_events
        from apps.admin_panel.permissions import assign_admin_roles
        from apps.admin_panel.tests.two_step_helpers import staff_login
        from apps.finance.payout_provider_events import handle_connect_payout_event
        from .factories import visible_page_text

        scenario, payout, account, _ = build_stripe_payout(
            prefix="lc-gbp-hold", country="GB"
        )
        gateway = FakeConnect(currency="GBP", arrival_rate=0.85, balance_available=10_000)
        gateway.payouts["outside"] = gateway._payout_snapshot("po_outside_gbp", 9999)
        monkeypatch.setattr(provider_events, "get_connect_gateway", lambda: gateway)

        note = handle_connect_payout_event(
            {"data": {"object": {"id": "po_outside_gbp", "object": "payout"}}},
            CONNECTED,
        )
        assert note == "unexpected_dashboard_payout"
        hold = FinanceHold.objects.get(account=account, cleared_at__isnull=True)
        assert hold.amount_exposure_eur_cents is None
        assert (hold.provider_amount_minor, hold.provider_currency) == (9999, "GBP")

        assign_admin_roles(scenario.admin, ["finance"])
        client = Client()
        staff_login(client, scenario.admin)
        with override_settings(
            STORAGES={
                "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
                "staticfiles": {
                    "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
                },
            }
        ):
            for url in (
                reverse("admin_console:payout-accounts"),
                reverse("admin_console:payout-detail", args=[payout.pk]),
                reverse("admin_console:user-detail", args=[payout.traveler_id])
                + "?tab=payouts",
            ):
                text = visible_page_text(client.get(url).content.decode())
                assert "99.99 GBP" in text, url
                assert "€99.99" not in text, url

    def test_unexpected_eur_payout_keeps_eur_exposure_and_provider_amount(
        self, h3, monkeypatch
    ):
        import apps.finance.payout_provider_events as provider_events
        from apps.finance.payout_provider_events import handle_connect_payout_event

        _, _, account, _ = build_stripe_payout(prefix="lc-eur-hold", country="FR")
        gateway = FakeConnect(currency="EUR")
        gateway.payouts["outside"] = gateway._payout_snapshot("po_outside_eur", 9999)
        monkeypatch.setattr(provider_events, "get_connect_gateway", lambda: gateway)

        note = handle_connect_payout_event(
            {"data": {"object": {"id": "po_outside_eur", "object": "payout"}}},
            CONNECTED,
        )
        assert note == "unexpected_dashboard_payout"
        hold = FinanceHold.objects.get(account=account, cleared_at__isnull=True)
        assert hold.amount_exposure_eur_cents == 9999
        assert (hold.provider_amount_minor, hold.provider_currency) == (9999, "EUR")


def _fields(snapshot):
    return {name: getattr(snapshot, name) for name in snapshot.__slots__}
