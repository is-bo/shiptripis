"""Anyone can pay a sender's payment, and the order says what happened (FP).

**Any sender payment can be paid by someone else.** The posting payment (the
fixed price, paid in full before publication) and a deal balance (only a
Boost is left to pay after acceptance) both go through the same payment
order, the same provider verification, the same ledger and the same refund
path. The only difference is who is standing at the checkout, and they get no
Deal authority for it.
"""

from __future__ import annotations

from datetime import timedelta

import pytest

from django.test import Client, TestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.boosts.services import set_boost_intent
from apps.deals.tests.phase4_factories import enable_mock_rail
from apps.finance.models import (
    GuestPaymentLink,
    PaymentAttempt,
    PaymentOrder,
    PaymentRefund,
)
from apps.finance.services import (
    GuestCheckoutInProgress,
    NotAuthorized,
    create_guest_link,
    resolve_guest_link,
    revoke_guest_link,
)
from apps.finance.settlement import assert_deal_reconciles
from apps.finance.tests.factories import (
    assert_page_withholds,
    build_scenario,
    deliver_mock_webhook,
    open_mock_checkout,
    pay_order_with_mock,
    posting_order_for,
    succeed_attempt,
    visible_page_text,
)


pytestmark = pytest.mark.usefixtures("simulated_stripe")

BOOST_EUR_CENTS = 500


def client_for(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user=user)
    return client


def boosted_balance(prefix):
    """A deal whose Boost is still to pay: the only balance left after FP."""

    scenario = build_scenario(prefix=prefix)
    set_boost_intent(
        delivery_request_id=scenario.delivery_request.pk,
        actor_id=scenario.sender.pk,
        amount_eur_cents=BOOST_EUR_CENTS,
    )
    deal = scenario.accept()
    balance = scenario.balance_order()
    assert balance.outstanding_eur_cents > 0
    return scenario, deal, balance


# --- guest payer --------------------------------------------------------------


class GuestPayerTests(TestCase):
    def _link(self, order, actor):
        return create_guest_link(order_id=order.pk, actor_id=actor.pk)

    def test_a_guest_can_pay_the_posting_payment_through_the_same_rails(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="j2g1", open_request=False)
        deposit = posting_order_for(scenario.delivery_request)
        issued = self._link(deposit, scenario.sender)
        assert issued.url.endswith(f"/pay/guest/{issued.token}")
        assert issued.reissued is False

        attempt = pay_order_with_mock(
            self.client,
            deposit,
            actor_id=None,
            guest_link=issued.link,
            guest_email="dad@example.com",
        )
        deposit.refresh_from_db()
        scenario.delivery_request.refresh_from_db()

        assert attempt.guest_link_id == issued.link.pk
        assert attempt.payer_id is None
        assert deposit.status == PaymentOrder.Status.PAID
        # Publication is the effect of the reconciled payment, whoever paid.
        assert scenario.delivery_request.status == "open"
        issued.link.refresh_from_db()
        assert issued.link.consumed_at is not None

    def test_a_guest_can_pay_a_deal_balance_and_gains_no_deal_authority(self):
        enable_mock_rail()
        scenario, deal, balance = boosted_balance("j2g2")
        issued = self._link(balance, scenario.sender)

        payload = APIClient().get(
            reverse("finance-guest-payment", args=[issued.token])
        )
        assert payload.status_code == 200, payload.data
        # The entire payload a guest is entitled to.
        assert payload.data["amount_eur_cents"] == balance.outstanding_eur_cents
        assert payload.data["purpose"] == "deal_balance"
        assert set(payload.data) == {
            "amount_eur_cents",
            "currency",
            "purpose",
            "description",
            "expires_at",
            "providers",
            # G1: what the next tap meets ("ready" or "in_progress"), never
            # who is paying.
            "checkout_state",
            # J7C: whether the page asks for a receipt address. Server config,
            # not a fact about the obligation or anyone attached to it.
            "receipt_email_required",
        }

        pay_order_with_mock(
            self.client,
            balance,
            actor_id=None,
            guest_link=issued.link,
            guest_email="aunt@example.com",
        )
        deal.refresh_from_db()
        assert deal.status == "funded"
        assert assert_deal_reconciles(deal.pk)["net"] == 0

        # The guest is not a party. Holding the token opens nothing else.
        anon = APIClient()
        assert anon.get(reverse("finance-deal-payment", args=[deal.pk])).status_code in (
            401,
            403,
        )
        assert anon.get(reverse("deals-detail", args=[deal.pk])).status_code in (
            401,
            403,
            404,
        )

    def test_an_expired_revoked_or_paid_link_all_fail_the_same_way(self):
        enable_mock_rail()
        scenario, _, balance = boosted_balance("j2g3")

        expired = self._link(balance, scenario.sender)
        GuestPaymentLink.objects.filter(pk=expired.link.pk).update(
            expires_at=timezone.now() - timedelta(seconds=1)
        )
        revoked = self._link(balance, scenario.sender)
        revoke_guest_link(order_id=balance.pk, actor_id=scenario.sender.pk)
        unknown = "not-a-real-token"

        anon = APIClient()
        for token in (expired.token, revoked.token, unknown):
            res = anon.get(reverse("finance-guest-payment", args=[token]))
            assert res.status_code == 404, token
            assert res.data["code"] == "guest_link_invalid"
            assert res.data["detail"] == "This payment link is not valid."

        # Once paid, the live link stops resolving too.
        live = self._link(balance, scenario.sender)
        pay_order_with_mock(
            self.client,
            balance,
            actor_id=None,
            guest_link=live.link,
            guest_email="uncle@example.com",
        )
        assert (
            anon.get(reverse("finance-guest-payment", args=[live.token])).status_code
            == 404
        )

    def test_only_the_owner_may_issue_or_revoke_a_link(self):
        scenario = build_scenario(prefix="j2g4", open_request=False)
        balance = posting_order_for(scenario.delivery_request)

        for stranger in (scenario.traveler, scenario.outsider):
            with self.assertRaises(NotAuthorized):
                create_guest_link(order_id=balance.pk, actor_id=stranger.pk)
            with self.assertRaises(NotAuthorized):
                revoke_guest_link(order_id=balance.pk, actor_id=stranger.pk)

    def test_reissuing_retires_the_previous_link_and_says_so(self):
        enable_mock_rail()
        scenario, _, balance = boosted_balance("j2g5")

        first = self._link(balance, scenario.sender)
        second = self._link(balance, scenario.sender)
        assert second.reissued is True

        first.link.refresh_from_db()
        assert first.link.revoked_at is not None
        with self.assertRaises(Exception):
            resolve_guest_link(first.token)
        assert resolve_guest_link(second.token).pk == second.link.pk
        # Exactly one live capability per obligation, always.
        assert (
            GuestPaymentLink.objects.filter(
                order=balance, revoked_at__isnull=True, consumed_at__isnull=True
            ).count()
            == 1
        )

    def test_a_link_cannot_be_replaced_out_from_under_a_payer_mid_checkout(self):
        enable_mock_rail()
        scenario, _, balance = boosted_balance("j2g6")
        issued = self._link(balance, scenario.sender)
        open_mock_checkout(
            balance,
            actor_id=None,
            guest_link=issued.link,
            guest_email="cousin@example.com",
        )

        with self.assertRaises(GuestCheckoutInProgress):
            create_guest_link(order_id=balance.pk, actor_id=scenario.sender.pk)

        # J7C: revoking is refused too. It could not have stopped the payer's
        # open hosted session -- the provider would still take the payment and
        # the webhook would still apply it -- so allowing it told the owner
        # something untrue. The owner can still pay the obligation themselves.
        with self.assertRaises(GuestCheckoutInProgress):
            revoke_guest_link(order_id=balance.pk, actor_id=scenario.sender.pk)

    def test_two_payers_on_one_obligation_cannot_fund_it_twice(self):
        enable_mock_rail()
        scenario, deal, balance = boosted_balance("j2g7")
        # Cash still due: the Boost; the posting payment is already credited.
        due = balance.outstanding_eur_cents
        issued = self._link(balance, scenario.sender)

        # A guest opens a checkout, then the sender opens their own. Only one
        # attempt may be open per obligation, so the first is superseded.
        guest_attempt = open_mock_checkout(
            balance,
            actor_id=None,
            guest_link=issued.link,
            guest_email="friend@example.com",
        )
        sender_attempt = open_mock_checkout(balance, actor_id=scenario.sender.pk)
        guest_attempt.refresh_from_db()
        assert guest_attempt.status == PaymentAttempt.Status.CANCELLED
        assert guest_attempt.failure_code == "superseded"

        # Both providers report success anyway. The obligation absorbs one; the
        # other is recorded honestly as unapplied and refunded in full.
        assert (
            deliver_mock_webhook(
                self.client, succeed_attempt(sender_attempt)
            ).status_code
            == 200
        )
        assert (
            deliver_mock_webhook(
                self.client, succeed_attempt(guest_attempt)
            ).status_code
            == 200
        )

        balance.refresh_from_db()
        assert balance.paid_eur_cents == due
        unapplied = PaymentAttempt.objects.filter(order=balance, is_unapplied=True)
        assert unapplied.count() == 1
        assert PaymentRefund.objects.filter(
            order=balance, reason=PaymentRefund.Reason.UNAPPLIED_PAYMENT
        ).exists()
        deal.refresh_from_db()
        assert deal.status == "funded"
        assert assert_deal_reconciles(deal.pk)["net"] == 0

    def test_the_shared_page_pays_without_a_login_and_hides_everything_else(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="j2g8", open_request=False)
        deposit = posting_order_for(scenario.delivery_request)
        issued = create_guest_link(order_id=deposit.pk, actor_id=scenario.sender.pk)

        anon = APIClient()
        page = anon.get(f"/pay/guest/{issued.token}")
        assert page.status_code == 200
        body = page.content.decode()
        euros, cents = divmod(deposit.amount_eur_cents, 100)
        assert f"€{euros}.{cents:02d}" in visible_page_text(body)
        assert_page_withholds(
            body,
            scenario.sender.email,
            scenario.traveler.email,
            str(deposit.public_reference),
            str(scenario.delivery_request.pk),
        )

        gone = anon.get("/pay/guest/definitely-not-a-token")
        assert gone.status_code == 404
        assert "no longer active" in gone.content.decode()

    def test_the_shared_page_hands_the_payer_to_the_provider(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="j2g9", open_request=False)
        deposit = posting_order_for(scenario.delivery_request)
        issued = create_guest_link(order_id=deposit.pk, actor_id=scenario.sender.pk)

        # G1: submitted as Chromium submits it under the page's no-referrer
        # policy, with Django's CSRF check on: `Origin: null`, no Referer.
        browser = Client(enforce_csrf_checks=True)
        posted = browser.post(
            f"/pay/guest/{issued.token}",
            {"accept_terms": "1", "provider": "stripe", "email": "neighbour@example.com"},
            secure=True,
            HTTP_ORIGIN="null",
        )

        assert posted.status_code == 302, posted
        attempt = PaymentAttempt.objects.get(order=deposit)
        assert posted["Location"] == attempt.checkout_url
        # The page starts exactly the same kind of attempt the app does, on the
        # same obligation, with no amount the payer could have influenced.
        assert attempt.guest_link_id == issued.link.pk
        assert attempt.payer_id is None
        assert attempt.amount_eur_cents == deposit.amount_eur_cents

        # A rail the page did not offer is refused rather than passed through.
        refused = browser.post(
            f"/pay/guest/{issued.token}",
            {"accept_terms": "1", "provider": "chargily", "email": "neighbour@example.com"},
            secure=True,
            HTTP_ORIGIN="null",
        )
        assert refused.status_code == 404


# --- the J3 success contract --------------------------------------------------


class PaymentSettlementContractTests(TestCase):
    def test_the_order_states_what_happened_without_naming_the_guest(self):
        enable_mock_rail()
        scenario = build_scenario(prefix="j2s1", open_request=False)
        deposit = posting_order_for(scenario.delivery_request)
        issued = create_guest_link(order_id=deposit.pk, actor_id=scenario.sender.pk)
        pay_order_with_mock(
            self.client,
            deposit,
            actor_id=None,
            guest_link=issued.link,
            guest_email="dad@example.com",
        )
        scenario.delivery_request.refresh_from_db()
        set_boost_intent(
            delivery_request_id=scenario.delivery_request.pk,
            actor_id=scenario.sender.pk,
            amount_eur_cents=BOOST_EUR_CENTS,
        )
        deal = scenario.accept()
        balance = scenario.balance_order()
        due = balance.amount_eur_cents

        sender = client_for(scenario.sender)
        res = sender.get(
            reverse("finance-order-detail", args=[balance.public_reference])
        )
        assert res.status_code == 200, res.data
        settlement = res.data["settlement"]
        assert settlement["is_settled"] is False
        # The posting payment covers the fixed price; only the Boost is left.
        assert settlement["amount_eur_cents"] == due
        assert settlement["deposit_credited_eur_cents"] == deposit.amount_eur_cents
        assert settlement["remaining_eur_cents"] == due - deposit.amount_eur_cents
        assert settlement["deal_id"] == deal.pk
        assert settlement["next_step"] == "pay_deal_balance"

        pay_order_with_mock(self.client, balance)
        res = sender.get(
            reverse("finance-order-detail", args=[balance.public_reference])
        )
        settlement = res.data["settlement"]
        assert settlement["is_settled"] is True
        assert settlement["remaining_eur_cents"] == 0
        assert settlement["paid_by"] == "self"
        assert settlement["next_step"] == "await_pickup"

        # The posting payment says a guest paid it, and does not say which guest.
        res = sender.get(
            reverse("finance-order-detail", args=[deposit.public_reference])
        )
        assert res.data["settlement"]["paid_by"] == "guest"
        assert "dad@example.com" not in str(res.data["settlement"])
