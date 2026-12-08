"""G-F: each checkout screen offers the next step the server can take."""

from datetime import timedelta
from unittest import mock

import pytest

from django.test import Client, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.finance import services
from apps.finance.guest_web import COPY
from apps.finance.models import GuestPaymentLink

from .factories import pay_order_with_mock
from .test_held_payments import STATES, TABLE, StatesAndEvents
from .test_posting_deposit import DepositTestCase

pytestmark = pytest.mark.usefixtures("simulated_stripe")


# Expected projections from every row of the G1-A attempt table.
SCREEN_STATES = {
    "opening": ("in_progress", "in_progress"),
    "never_opened": ("ready", "ready"),
    "open": ("resumable", "ready"),
    "closing": ("ready", "ready"),
    "settling": ("settling", "in_progress"),
    "ended_unconfirmed": ("inactive", "inactive"),
    "paid": ("paid", "paid"),
    "ended_confirmed": ("ready", "ready"),
    "held": ("under_review", "in_progress"),
    "no_debit": ("ready", "ready"),
    "returned": ("ready", "ready"),
    "held_again": ("under_review", "in_progress"),
}


class CheckoutGateTableTests(StatesAndEvents):
    def check_read_and_tap(self, state, caller):
        getattr(self, f"state_{state}")()
        at = timezone.now()
        owner_state, guest_state = SCREEN_STATES[state]
        guest_page = reverse("payment-guest-page", args=[self.token])
        owner = APIClient()
        owner.force_authenticate(self.owner)
        with mock.patch.object(services.timezone, "now", return_value=at):
            detail = owner.get(
                reverse("finance-order-detail", args=[self.order.public_reference])
            )
            assert detail.status_code == 200
            assert detail.data["checkout_state"] == owner_state
            assert detail.data["resume_provider"] == (
                "stripe" if owner_state == "resumable" else None
            )

            quote = self.client.get(guest_page, {"format": "json"})
            assert quote.status_code == (404 if guest_state == "inactive" else 200)
            assert quote.json()["checkout_state"] == guest_state
            page = self.client.get(guest_page, {"lang": "en"})
            assert page.status_code == quote.status_code
            html = page.content.decode()
            if guest_state == "ready":
                assert 'method="post"' in html
            else:
                assert 'method="post"' not in html
                copy = {
                    "in_progress": "in_progress_title",
                    "inactive": "invalid_title",
                    "paid": "paid_title",
                }
                assert COPY["en"][copy[guest_state]] in html
            if guest_state == "in_progress":
                assert COPY["en"]["in_progress_body"] in html
                assert "nothing was charged" not in html.lower()

            tap = TABLE[f"{caller}_tap"][state]
            expected = tap[0] if isinstance(tap, tuple) else tap
            assert self.tap(getattr(self, f"{caller}_taps")) == expected

    @override_settings(TRANSACTIONAL_EMAIL_ENABLED=True)
    def test_a_held_browser_post_renders_only_the_waiting_page(self):
        self.state_held()
        page = self.client.post(
            reverse("payment-guest-page", args=[self.token]),
            {"provider": "stripe", "email": "invalid"},
        )
        assert page.status_code == 409
        html = page.content.decode()
        assert COPY["en"]["in_progress_body"] in html
        assert 'method="get"' in html
        assert 'method="post"' not in html

    def test_paid_guest_page_has_no_payment_authority_or_extra_fields(self):
        original = services.find_guest_link(self.token)
        replacement = services.create_guest_link(
            order_id=self.order.pk,
            actor_id=self.owner.pk,
        )
        GuestPaymentLink.objects.filter(pk=original.pk).update(
            expires_at=timezone.now() - timedelta(seconds=1)
        )
        pay_order_with_mock(self.client, self.order)
        for token in (self.token, replacement.token):
            with self.subTest(token=token):
                path = reverse("payment-guest-page", args=[token])
                result = self.client.get(path, {"format": "json"})
                assert result.status_code == 200
                assert result.json() == {"checkout_state": "paid"}
                assert result["Referrer-Policy"] == "no-referrer"
                assert {"private", "no-store"} <= set(
                    result["Cache-Control"].split(", ")
                )
                assert (
                    "already been completed"
                    in self.client.get(path, {"lang": "en"}).content.decode()
                )
                assert (
                    self.client.get(
                        reverse("finance-guest-payment", args=[token])
                    ).status_code
                    == 404
                )
                assert (
                    APIClient()
                    .post(
                        reverse("finance-guest-checkout", args=[token]),
                        {"accept_terms": "1", "provider": "stripe"},
                        format="json",
                    )
                    .status_code
                    == 404
                )
        unknown = Client().get(
            reverse("payment-guest-page", args=["never-issued"]), {"format": "json"}
        )
        assert unknown.status_code == 404
        assert unknown.json() == {
            "code": "guest_link_invalid",
            "checkout_state": "inactive",
        }


def _gate_test(state, caller):
    def test(self):
        self.check_read_and_tap(state, caller)

    return test


assert set(SCREEN_STATES) == set(STATES)
for _state in STATES:
    for _caller in ("owner", "guest"):
        setattr(
            CheckoutGateTableTests,
            f"test_{_caller}_{_state}",
            _gate_test(_state, _caller),
        )


class DepositCheckoutSummaryTests(DepositTestCase):
    def test_the_deposit_summary_shows_a_hold_without_attempt_history(self):
        request = self.scenario.delivery_request
        order = services.ensure_posting_deposit_order(
            delivery_request=request,
            policy=self.scenario.policy,
        )
        session = services.start_checkout(
            order_id=order.pk, provider="stripe", actor_id=self.scenario.sender.pk
        )
        services.reconcile_attempt(
            attempt_id=session.attempt.pk,
            outcome="succeeded",
            provider_amount_minor=1,
            provider_currency="EUR",
        )
        owner = self.client_for(self.scenario.sender)
        summary = owner.get(reverse("finance-posting-deposit", args=[request.pk]))
        assert summary.status_code == 200
        assert summary.data["order"]["checkout_state"] == "under_review"
        assert summary.data["order"]["resume_provider"] is None
        assert "attempts" not in summary.data["order"]

    def test_the_cancelled_deposit_summary_stays_closed(self):
        request = self.scenario.delivery_request
        order = services.ensure_posting_deposit_order(
            delivery_request=request,
            policy=self.scenario.policy,
        )
        services.cancel_order(order_id=order.pk, reason="cancelled")
        request.status = request.Status.CANCELLED
        request.save(update_fields=["status"])
        owner = self.client_for(self.scenario.sender)
        summary = owner.get(reverse("finance-posting-deposit", args=[request.pk]))
        assert summary.status_code == 200
        assert summary.data["order"]["checkout_state"] == "inactive"
        assert summary.data["order"]["resume_provider"] is None
