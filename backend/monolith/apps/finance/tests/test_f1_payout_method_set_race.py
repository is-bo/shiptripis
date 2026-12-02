"""F1: funding reads a traveler's payout methods as one set.

A preference change from DZD only to EUR only disables the DZD row and inserts
the EUR one in one transaction. Row locks alone do not make that atomic for a
reader: funding's method query waits for the DZD row, then sees it disabled,
and never sees the EUR row the change inserted after the query began. It would
refuse with `payout_preference_required`, a state that neither committed
preference had. Both sides now take the traveler's method-set
lock (`apps.core.financial_locks.lock_payout_method_set`) first.

Real threads, real connections, real locks, on PostgreSQL only. Each test pauses
one side while it holds the set, proves the other side's backend is waiting for
this traveler's set lock and that the first side's backend is the one blocking
it, then lets both finish. Every worker exception is re-raised in the main
thread.
"""

from __future__ import annotations

import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from threading import Event
from unittest.mock import patch

from django.db import connection, connections
from django.test import TransactionTestCase, override_settings
from rest_framework.test import APIClient

from apps.core.financial_locks import PAYOUT_METHOD_SET_LOCK
from apps.finance import payout_snapshots
from apps.finance.models import PaymentRefund, Payout
from apps.finance.providers.chargily import TEST_API_BASE
from apps.finance.payout_profile_api import PayoutMethodsView
from apps.finance.payout_profiles import set_preference

from .factories import (
    build_scenario,
    enable_test_chargily,
    pending_test_capture,
    ready_for_test_eur,
    reconcile_test_capture,
)
from .test_phase8fh2_accounts import H2

POSTGRES_ONLY = unittest.skipUnless(
    connection.vendor == "postgresql",
    "The method-set guarantee is PostgreSQL lock behaviour.",
)


def in_own_connection(fn):
    """Run `fn` on this thread's own connection and always close it after."""

    def run():
        try:
            return fn()
        finally:
            connections.close_all()

    return run


@POSTGRES_ONLY
@override_settings(**H2)
class PayoutMethodSetRaceTest(TransactionTestCase):
    def setUp(self):
        publisher = patch("apps.core.redis_bus.publish_after_commit")
        publisher.start()
        self.addCleanup(publisher.stop)
        enable_test_chargily()
        scenario = build_scenario(prefix="f1race")
        self.traveler = scenario.traveler
        # Only an enabled DZD row exists, as the single-currency POST leaves it.
        # The traveler chooses a payout currency before any acceptance (O-01).
        self.dzd = set_preference(
            actor=self.traveler, currency="DZD", enabled=True, expected_revision=0
        )
        self.deal = scenario.accept(reward_eur_cents=6_000)
        self.capture = pending_test_capture(scenario.balance_order(), provider="chargily")

    def change_to_eur_only(self):
        client = APIClient()
        client.force_authenticate(self.traveler)
        return client.patch(
            "/api/payouts/methods",
            {
                "preference": "eur_only",
                "eur_revision": 0,
                "dzd_revision": self.dzd.revision,
                "country": "FR",
                "consent_policy": "payout_profile_v1",
            },
            format="json",
        )

    def fund(self):
        return reconcile_test_capture(self.capture)

    def wait_until_blocked(self, pids, *, on_method_set):
        """Prove the leading backend blocks the specific trailing transaction."""

        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            if "trailing" in pids:
                with connection.cursor() as cursor:
                    if on_method_set:
                        cursor.execute(
                            "SELECT %s = ANY(pg_blocking_pids(l.pid)) FROM pg_locks l "
                            "WHERE l.pid = %s AND l.locktype = 'advisory' AND NOT l.granted "
                            "AND l.classid::bigint = %s AND l.objid::bigint = %s "
                            "AND l.objsubid = 2",
                            [pids["leading"], pids["trailing"], PAYOUT_METHOD_SET_LOCK,
                             self.traveler.pk & 0x7FFFFFFF],
                        )
                    else:
                        # Acceptance already locks both User eligibility rows.
                        cursor.execute(
                            "SELECT %s = ANY(pg_blocking_pids(%s))",
                            [pids["leading"], pids["trailing"]],
                        )
                    row = cursor.fetchone()
                if row and row[0]:
                    return
            time.sleep(0.05)
        self.fail("The second transaction never waited for the leading transaction.")

    def race(self, first, second, *, pause, on_method_set=True):
        """Start `first`, hold it inside its transaction, then start `second`.

        `pause` is patched to block `first` while it holds the method set. Both
        results are returned; an exception in either is raised here.
        """

        holding, release = Event(), Event()
        target, attribute = pause
        original = getattr(target, attribute)
        pids = {}

        def paused(*args, **kwargs):
            holding.set()
            if not release.wait(30):
                raise AssertionError("The race was never released.")
            return original(*args, **kwargs)

        def tracked(name, fn):
            def run():
                with connection.cursor() as cursor:
                    cursor.execute("SELECT pg_backend_pid()")
                    pids[name] = cursor.fetchone()[0]
                return fn()

            return run

        with ThreadPoolExecutor(max_workers=2) as pool, patch.object(target, attribute, paused):
            leading = pool.submit(in_own_connection(tracked("leading", first)))
            try:
                self.assertTrue(holding.wait(30), "The first side never held the set.")
                trailing = pool.submit(in_own_connection(tracked("trailing", second)))
                self.wait_until_blocked(pids, on_method_set=on_method_set)
            finally:
                release.set()
            return leading.result(timeout=60), trailing.result(timeout=60)

    def test_capture_waits_for_the_whole_switch_and_refunds_the_old_rail(self):
        response, outcome = self.race(
            self.change_to_eur_only, self.fund, pause=(PayoutMethodsView, "get")
        )
        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(response.data["preference"], "eur_only")
        self.assertEqual(outcome, "unapplied_payment_refunded")
        self.capture.refresh_from_db()
        self.assertTrue(self.capture.is_unapplied)
        self.assertFalse(Payout.objects.filter(deal_id=self.deal.pk).exists())
        self.assertEqual(PaymentRefund.objects.filter(attempt=self.capture, provider="chargily").count(), 1)

    def test_preference_change_waits_for_capture_and_keeps_the_funded_rail(self):
        outcome, response = self.race(
            self.fund, self.change_to_eur_only, pause=(payout_snapshots, "choose_method")
        )
        self.assertEqual(outcome, "applied")
        payout = Payout.objects.get(deal_id=self.deal.pk)
        self.assertEqual((payout.method, payout.payout_currency), ("manual", "DZD"))
        self.assertEqual(payout.fx_source_attempt_id, self.capture.pk)
        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(response.data["preference"], "eur_only")
        self.assertEqual(self.fund(), "already_succeeded")
        self.assertEqual(Payout.objects.filter(deal_id=self.deal.pk).count(), 1)

    def first_dzd_choice(self):
        client = APIClient()
        client.force_authenticate(self.traveler)
        return client.patch("/api/payouts/methods", {
            "preference": "dzd_only", "eur_revision": self.eur.revision, "dzd_revision": 0,
            "consent_policy": "payout_profile_v1",
        }, format="json")

    def test_capture_waits_for_the_first_preference_insert(self):
        world = build_scenario(prefix="c1-first-capture")
        # The traveler chooses a payout currency before any acceptance (O-01).
        self.eur = ready_for_test_eur(world.traveler)
        world.accept(reward_eur_cents=6000)
        self.traveler = world.traveler
        self.capture = pending_test_capture(world.balance_order(), provider="chargily")
        response, outcome = self.race(
            self.first_dzd_choice, self.fund, pause=(PayoutMethodsView, "get"),
        )
        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(outcome, "applied")
        self.assertEqual(Payout.objects.get(deal=world.deal).funding_attempt_id, self.capture.pk)

    @override_settings(
        CHARGILY_SECRET_KEY="test_sk_c1_race", CHARGILY_API_BASE=TEST_API_BASE,
    )
    def test_checkout_waits_for_the_first_preference_insert(self):
        from apps.finance.providers import CheckoutResult
        from apps.finance.providers.chargily import ChargilyGateway
        from apps.finance.services import start_checkout

        world = build_scenario(prefix="c1-first-choice")
        # The traveler chooses a payout currency before any acceptance (O-01).
        self.eur = ready_for_test_eur(world.traveler)
        world.accept(reward_eur_cents=6000)
        self.traveler = world.traveler
        order = world.balance_order()

        def checkout():
            return start_checkout(order_id=order.pk, provider="chargily", actor_id=order.owner_id)

        with patch.object(ChargilyGateway, "create_checkout", return_value=CheckoutResult(
            provider_session_id="chk_c1_first_choice",
            checkout_url="https://pay.chargily.invalid/c1-first-choice",
        )) as create:
            response, session = self.race(self.first_dzd_choice, checkout, pause=(PayoutMethodsView, "get"))
        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(response.data["preference"], "dzd_only")
        self.assertEqual(session.attempt.payment_currency, "DZD")
        create.assert_called_once()
        self.assertEqual(order.attempts.count(), 1)

    @override_settings(CHARGILY_SECRET_KEY="test_sk_c1_race", CHARGILY_API_BASE=TEST_API_BASE)
    def test_checkout_waits_for_the_switch_and_refuses_the_old_rail(self):
        from apps.finance.providers.chargily import ChargilyGateway
        from apps.finance.services import FundingRefused, start_checkout

        order = self.capture.order

        def checkout():
            try:
                start_checkout(order_id=order.pk, provider="chargily", actor_id=order.owner_id)
            except FundingRefused as exc:
                return exc.code
            return "opened"

        with patch.object(ChargilyGateway, "create_checkout") as create:
            response, outcome = self.race(
                self.change_to_eur_only, checkout, pause=(PayoutMethodsView, "get"),
            )
        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(outcome, "payment_currency_not_accepted")
        create.assert_not_called()
        self.assertEqual(order.attempts.count(), 1)

    def _full_deposit(self, prefix):
        from apps.finance.models import PaymentOrder

        world = build_scenario(prefix=prefix, open_request=False)
        deposit = PaymentOrder.objects.create(
            owner=world.sender, delivery_request=world.delivery_request,
            purpose="posting_deposit", amount_eur_cents=7500,
            business_settings_version=world.policy.settings_version,
            terms_snapshot=world.policy.snapshot(),
        )
        deposit_capture = pending_test_capture(deposit, provider="chargily")
        self.assertEqual(reconcile_test_capture(deposit_capture), "applied")
        world.delivery_request.refresh_from_db()
        world.propose(reward_eur_cents=6000)
        self.traveler = world.traveler
        self.dzd = set_preference(actor=self.traveler, currency="DZD", enabled=True, expected_revision=0)
        return world, deposit_capture

    def test_full_deposit_in_another_currency_waits_for_the_switch_and_pays_the_fee(self):
        """P-1: the switched-to EUR traveler still accepts; the DZD deposit is fee credit."""

        from apps.deals.models import Deal
        from apps.finance.models import PaymentOrder

        world, capture = self._full_deposit("c1-deposit-after")

        response, deal = self.race(
            self.change_to_eur_only, world.accept, pause=(PayoutMethodsView, "get"),
            on_method_set=False,
        )
        self.assertEqual(response.status_code, 200, response.data)
        deal.refresh_from_db()
        self.assertEqual(deal.status, Deal.Status.PAYMENT_REQUIRED)
        balance = PaymentOrder.objects.get(deal=deal, purpose="deal_balance")
        self.assertEqual(balance.credit_source_id, capture.order_id)
        self.assertEqual(balance.credited_eur_cents, deal.terms.platform_total_minor)
        self.assertEqual(
            balance.outstanding_eur_cents,
            int(deal.terms.sender_total_minor) - balance.credited_eur_cents,
        )
        # Nothing is refunded until the deal is funded; the unused part then
        # goes back on its own Chargily capture.
        self.assertFalse(capture.refunds.exists())

    def test_full_deposit_funds_once_before_the_waiting_preference_switch(self):
        from apps.deals.models import Deal
        from apps.finance.models import LedgerTransaction

        world, capture = self._full_deposit("c1-deposit-before")
        deal, response = self.race(
            world.accept, self.change_to_eur_only,
            pause=(payout_snapshots, "choose_method"), on_method_set=False,
        )
        deal.refresh_from_db()
        self.assertEqual(response.status_code, 200, response.data)
        self.assertEqual(deal.status, Deal.Status.FUNDED)
        order = world.balance_order()
        self.assertEqual(order.credited_eur_cents, 7500)
        self.assertEqual(order.attempts.count(), 0)
        payout = Payout.objects.get(deal=deal)
        self.assertEqual(payout.payout_currency, "DZD")
        self.assertEqual(payout.funding_attempt_id, capture.pk)
        self.assertEqual(LedgerTransaction.objects.filter(kind="deal_funding", entries__deal_id=deal.pk).distinct().count(), 1)
