"""FP: offers use the request's fixed posting payment, never the active fee.

The sender pays the fixed price before posting. Every offer for the request
carries exactly the economics of that paid posting order, recomputed from the
order's own settings revision, and a commission change after posting cannot
move the offer's fee. A request with no paid posting payment is refused with
`posting_payment_missing`.
"""

from __future__ import annotations

from copy import deepcopy

import pytest

from django.test import TestCase
from django.urls import reverse
from rest_framework.test import APIClient

from apps.core.business_settings import (
    activate_business_settings,
    get_active_business_settings,
)
from apps.core.models import BusinessSettingsVersion
from apps.finance.models import PaymentOrder
from apps.finance.services import posting_payment_economics
from apps.finance.tests.factories import build_scenario
from apps.matching.models import Offer
from apps.parcels.models import ParcelRequest

pytestmark = pytest.mark.usefixtures("simulated_stripe")


def client_for(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user=user)
    return client


def propose(scenario, body: dict | None = None):
    return client_for(scenario.sender).post(
        reverse("matches-propose-v1"),
        {
            "parcel_id": scenario.delivery_request.pk,
            "journey_id": scenario.journey.pk,
            "start_leg_id": scenario.leg.pk,
            "end_leg_id": scenario.leg.pk,
            **(body or {}),
        },
        format="json",
    )


class FixedPriceOfferTests(TestCase):
    def test_the_offer_and_quote_carry_the_posting_payment_economics(self):
        scenario = build_scenario(prefix="fp-offer")
        economics = posting_payment_economics(scenario.delivery_request)
        order = PaymentOrder.objects.get(
            delivery_request=scenario.delivery_request,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
        )
        assert order.amount_eur_cents == economics["sender_total_minor"]

        proposed = propose(scenario)
        assert proposed.status_code == 201, proposed.data
        offer = Offer.objects.get(pk=proposed.data["id"])
        assert offer.traveler_reward_minor == economics["traveler_reward_minor"]
        assert offer.commission_rate_bps == economics["commission_rate_bps"]
        assert offer.platform_fee_minor == economics["platform_fee_minor"]
        assert offer.sender_total_minor == economics["sender_total_minor"]
        assert offer.terms_snapshot["commission_rate_bps"] == economics["commission_rate_bps"]

        quote = client_for(scenario.sender).post(
            reverse("matches-quote-v1"),
            {
                "parcel_id": scenario.delivery_request.pk,
                "journey_id": scenario.journey.pk,
            },
            format="json",
        )
        assert quote.status_code == 200, quote.data
        assert quote.data["pricing"] == {
            "currency": "EUR",
            "traveler_reward_eur_cents": economics["traveler_reward_minor"],
            "economics": economics,
        }

    def test_a_commission_change_after_posting_does_not_change_the_offer_fee(self):
        scenario = build_scenario(prefix="fp-commission")
        posted = get_active_business_settings()
        posted_economics = posting_payment_economics(scenario.delivery_request)
        assert posted_economics["commission_rate_bps"] == posted.commission_rate_bps

        new_active = BusinessSettingsVersion.objects.create(
            version=posted.version + 1,
            status=BusinessSettingsVersion.Status.DRAFT,
            canonical_currency=posted.canonical_currency,
            commission_rate_bps=1_000,
            pricing_version=posted.pricing_version,
            policy=deepcopy(posted.policy),
        )
        activate_business_settings(new_active)

        proposed = propose(scenario)
        assert proposed.status_code == 201, proposed.data
        offer = Offer.objects.get(pk=proposed.data["id"])
        assert offer.commission_rate_bps == posted_economics["commission_rate_bps"]
        assert offer.platform_fee_minor == posted_economics["platform_fee_minor"]
        assert offer.sender_total_minor == posted_economics["sender_total_minor"]
        assert offer.traveler_reward_minor == posted_economics["traveler_reward_minor"]
        # The offer's policy revision is the active one, for compatibility and
        # reservation policy; its money came from the posting order's revision.
        assert offer.business_settings_version_id == new_active.pk
        assert offer.terms_snapshot["business_settings_version"] == new_active.version
        assert offer.terms_snapshot["commission_rate_bps"] == (
            posted_economics["commission_rate_bps"]
        )

    def test_a_request_without_a_paid_posting_payment_refuses_the_offer(self):
        scenario = build_scenario(prefix="fp-missing", open_request=False)
        ParcelRequest.objects.filter(pk=scenario.delivery_request.pk).update(
            status=ParcelRequest.Status.OPEN
        )
        scenario.delivery_request.refresh_from_db()

        response = propose(scenario)

        assert response.status_code == 409, response.data
        assert response.data["code"] == "posting_payment_missing"
        assert not Offer.objects.exists()
