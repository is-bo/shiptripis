"""P2: a payer can restart their own open checkout.

A checkout the owner opened is otherwise handed back until it expires. Restart
takes the path a tap on another rail already takes: the open checkout is
settled at its provider first, and replaced only once that provider confirms it
can no longer collect. A payment taken or settling through it is never
replaced, and a checkout its provider cannot close answers 409, not a second
checkout.
"""

from __future__ import annotations

import pytest

from django.urls import reverse

from apps.finance.models import PaymentAttempt, PaymentOrder
from apps.finance.providers import ProviderUnavailable
from apps.finance.providers.mock import MockGateway
from apps.finance.services import (
    CheckoutInProgress,
    OrderNotCollectable,
    reconcile_attempt,
    start_checkout,
)

from . import test_guest_payment as guest_payment

pytestmark = pytest.mark.usefixtures("simulated_stripe")


class CheckoutRestartTests(guest_payment.GuestPaymentTestCase):
    owner_starts = guest_payment.OpenCheckoutTests.owner_starts
    attempts = guest_payment.OpenCheckoutTests.attempts
    assert_only_payable = guest_payment.OpenCheckoutTests.assert_only_payable

    def setUp(self):
        super().setUp()
        MockGateway.reset()

    def endpoint(self) -> str:
        return reverse(
            "finance-order-checkout", args=[str(self.order.public_reference)]
        )

    def restart(self):
        return start_checkout(
            order_id=self.order.pk,
            provider="stripe",
            actor_id=self.scenario.sender.pk,
            restart=True,
        )

    def test_restart_replaces_the_owners_open_checkout(self):
        owner = self.client_for(self.scenario.sender)
        first = owner.post(self.endpoint(), {"provider": "stripe"}, format="json")
        assert first.status_code == 201, first.data

        response = owner.post(
            self.endpoint(), {"provider": "stripe", "restart": True}, format="json"
        )

        assert response.status_code == 201, response.data
        old = self.attempts().get(checkout_url=first.data["checkout_url"])
        assert old.status == PaymentAttempt.Status.CANCELLED
        assert old.failure_code == "superseded"
        assert not MockGateway.is_payable(old.provider_session_id)
        live = self.attempts().get(status__in=PaymentAttempt.OPEN_STATUSES)
        assert live.pk != old.pk
        assert response.data["checkout_url"] == live.checkout_url
        assert live.checkout_url != first.data["checkout_url"]
        self.assert_only_payable(live)

    def test_without_restart_the_same_checkout_is_handed_back(self):
        owner = self.client_for(self.scenario.sender)
        first = owner.post(self.endpoint(), {"provider": "stripe"}, format="json")
        again = owner.post(self.endpoint(), {"provider": "stripe"}, format="json")

        assert first.status_code == 201
        assert again.status_code == 200
        assert again.data["checkout_url"] == first.data["checkout_url"]
        assert self.attempts().count() == 1

    def test_restart_after_the_provider_took_a_payment_records_it(self):
        first = self.owner_starts().attempt
        MockGateway.mark(first.provider_session_id, "succeeded")

        with self.assertRaises(OrderNotCollectable):
            self.restart()

        first.refresh_from_db()
        assert first.status == PaymentAttempt.Status.SUCCEEDED
        assert first.checkout_final_at is not None
        self.order.refresh_from_db()
        assert self.order.status == PaymentOrder.Status.PAID
        assert MockGateway.checkout_session_ids() == [first.provider_session_id]

    def test_restart_never_replaces_a_payment_that_is_settling(self):
        first = self.owner_starts().attempt
        reconcile_attempt(attempt_id=first.pk, outcome="processing")

        with self.assertRaises(CheckoutInProgress):
            self.restart()

        kept = self.attempts().get()
        assert kept.pk == first.pk
        assert kept.status == PaymentAttempt.Status.PROCESSING
        assert MockGateway.checkout_session_ids() == [first.provider_session_id]

    def test_a_restart_whose_provider_cannot_close_it_says_in_progress(self):
        first = self.owner_starts().attempt
        MockGateway.fail_close(first.provider_session_id, ProviderUnavailable("down"))

        with self.assertRaises(CheckoutInProgress):
            self.restart()
        response = self.client_for(self.scenario.sender).post(
            self.endpoint(), {"provider": "stripe", "restart": True}, format="json"
        )

        assert response.status_code == 409
        assert response.data["code"] == "checkout_in_progress"
        assert "checkout_url" not in response.data
        kept = self.attempts().get()
        assert kept.pk == first.pk
        assert kept.status == PaymentAttempt.Status.CHECKOUT_PENDING
        self.assert_only_payable(kept)

    def test_restart_with_no_open_checkout_opens_one(self):
        session = self.restart()

        assert session.created is True
        assert session.attempt.checkout_url
        self.assert_only_payable(session.attempt)

    def test_a_member_who_does_not_own_the_order_cannot_restart_it(self):
        response = self.client_for(self.scenario.outsider).post(
            self.endpoint(), {"provider": "stripe", "restart": True}, format="json"
        )

        assert response.status_code == 403
        assert response.data["code"] == "not_authorized"
        assert not self.attempts().exists()
