"""All limits and routes here are fictional, scoped to the individual test."""

from datetime import timedelta
from decimal import Decimal
from types import SimpleNamespace

import pytest
from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.exceptions import ValidationError

from apps.core import commercial_routes as routes
from apps.core.business_settings import get_active_business_settings
from apps.core.financial_locks import lock_deal_aggregate
from apps.core.models import BusinessSettingsVersion
from apps.deals.services import funding_refusal
from apps.discovery.listings import listable_requests, listable_journeys
from apps.finance.tests.factories import build_scenario
from apps.parcels.models import DeliveryRequest
from apps.parcels.services import update_delivery_request
from apps.parcels.tests.test_phase8fb_item_photo import _PhotoTestBase
from apps.problems.services import ProblemError, report_problem
from apps.trips.models import JourneyLeg

pytestmark = pytest.mark.usefixtures("simulated_stripe")


def rule(**changes):
    return {
        "enabled": True,
        "revision": "fixture-revision",
        "modes": ["DRIVE", "SEA", "FLIGHT"],
        "categories": ["small_box", "documents"],
        "max_weight_g": 3000,
        "max_value_eur_cents": 15000,
        "documents": {"fixture": {"en": "Example", "fr": "Exemple", "ar": "مثال"}},
        "instructions": {
            "en": "Sample instructions",
            "fr": "Consignes",
            "ar": "تعليمات",
        },
        "claims": {
            "max_eur_cents": 6000,
            "escalate_eur_cents": 5000,
            "report_hours": 24,
        },
        **changes,
    }


def configure(catalogue):
    active = get_active_business_settings()
    BusinessSettingsVersion.objects.filter(pk=active.pk).update(
        policy={**active.policy, "commercial_routes": catalogue}
    )


def assent(origin, destination):
    return {
        "token": routes.preview(origin, destination)["token"],
        "documents": ["fixture"],
    }


@override_settings(COMMERCIAL_ROUTES_ENABLED=True)
class CommercialPostingTests(_PhotoTestBase):
    def test_preview_proves_which_rule_was_accepted(self):
        configure({"FR>DZ": rule()})
        data = self.payload()
        quote = self.client.post(
            reverse("parcels-pricing-quote"),
            {
                key: data[key]
                for key in (
                    "category",
                    "actual_weight_kg",
                    "length_cm",
                    "width_cm",
                    "height_cm",
                    "pickup_place_id",
                    "delivery_place_id",
                    "ready_window_end",
                    "deadline_at",
                )
            },
            format="json",
        )
        assert quote.status_code == 200, quote.data
        info = quote.data["commercial_route"]
        assert info["direction"] == "FR>DZ"
        assert info["instructions"]["fr"] == "Consignes"
        assert info["documents"]["fixture"]["ar"] == "مثال"
        acceptance = {"token": info["token"], "documents": ["fixture"]}
        for invalid in (
            None,
            {**acceptance, "documents": []},
            {**acceptance, "token": "unreviewed"},
        ):
            body = (
                {**data, "commercial_assent": invalid} if invalid is not None else data
            )
            assert (
                self.client.post(
                    reverse("parcels-delivery-v1-create"), body, format="json"
                ).status_code
                == 400
            )
        assert not DeliveryRequest.objects.exists()
        result = self.client.post(
            reverse("parcels-delivery-v1-create"),
            {**data, "commercial_assent": acceptance},
            format="json",
        )
        assert result.status_code == 201, result.data
        parcel = DeliveryRequest.objects.get()
        assert parcel.commercial_declaration["rule"]["direction"] == "FR>DZ"
        assert routes.parcel_allowed(parcel)
        configure({"FR>DZ": rule(max_weight_g=4000)})
        assert not routes.parcel_allowed(parcel)

    def test_directions_modes_transfers_and_missing_rules(self):
        fr, dz = self.pickup_place, self.delivery_place

        def leg(a, b, mode):
            return SimpleNamespace(origin_place=a, destination_place=b, mode=mode)

        for mode in JourneyLeg.Mode.values:
            configure({"FR>DZ": rule(modes=[mode])})
            assert routes.journey_allowed([leg(fr, dz, mode)])
            assert not routes.journey_allowed([leg(dz, fr, mode)])
            configure({"FR>DZ": rule(enabled=False), "DZ>FR": rule(modes=[mode])})
            assert not routes.journey_allowed([leg(fr, dz, mode)])
            assert routes.journey_allowed([leg(dz, fr, mode)])
        other_city = SimpleNamespace(country_id="FR")
        domestic = leg(other_city, fr, "DRIVE")
        transfer = [domestic, leg(fr, dz, "FLIGHT")]
        configure({"FR>DZ": rule()})
        assert not routes.journey_allowed(transfer)
        configure({"FR>DZ": rule(), "FR>FR": rule(modes=["DRIVE"])})
        assert routes.journey_allowed(transfer)
        configure({"FR>DZ": rule(modes=["SEA"]), "FR>FR": rule()})
        assert not routes.journey_allowed(transfer)
        for invalid in (
            None,
            {},
            {"enabled": True},
            rule(max_weight_g=True),
            rule(instructions={"en": "only"}),
        ):
            configure({"FR>DZ": invalid})
            assert not routes.preview(fr, dz)["available"]

    def test_facts_and_required_documents_are_rechecked_on_the_server(self):
        configure({"FR>DZ": rule()})
        fr, dz = self.pickup_place, self.delivery_place
        args = dict(
            origin=fr,
            destination=dz,
            category="small_box",
            weight=Decimal("3"),
            value=15000,
            assent=assent(fr, dz),
        )
        assert routes.accept(**args)["rule"]["max_weight_g"] == 3000
        for changed in (
            {"weight": Decimal("3.01")},
            {"category": "other"},
            {"value": 15001},
            {"destination": fr},
            {"assent": {}},
            {"value": True},
        ):
            with self.assertRaises(routes.RouteRefused):
                routes.accept(**{**args, **changed})


class CommercialBookingTests(TestCase):
    def setUp(self):
        self.world = build_scenario(prefix="commercial-route")
        self.parcel = self.world.delivery_request
        self.route = "DZ>DZ"
        configure({self.route: rule()})

    def test_switch_off_preserves_pilot(self):
        configure({})
        assert routes.journey_allowed([self.world.leg])
        assert routes.parcel_allowed(self.parcel)
        assert self.world.accept()

    def declare(self):
        p = self.parcel
        p.commercial_declaration = routes.accept(
            origin=p.pickup_place,
            destination=p.delivery_place,
            category=p.category,
            weight=p.actual_weight_kg,
            value=p.declared_value_eur_cents,
            assent=assent(p.pickup_place, p.delivery_place),
        )
        p.save(update_fields=["commercial_declaration"])

    @override_settings(COMMERCIAL_ROUTES_ENABLED=True)
    def test_settings_change_blocks_discovery_update_matching_and_new_funding(self):
        self.declare()
        at = timezone.now()
        assert listable_requests(at=at).filter(pk=self.parcel.pk).exists()
        assert (
            listable_journeys(at=at, sea_legs_enabled=True)
            .filter(pk=self.world.journey.pk)
            .exists()
        )
        configure({})
        assert not listable_requests(at=at).exists()
        assert not listable_journeys(at=at, sea_legs_enabled=True).exists()
        with self.assertRaises(ValidationError):
            update_delivery_request(
                request_id=self.parcel.pk,
                actor_id=self.world.sender.pk,
                changes={"deadline_at": self.parcel.deadline_at + timedelta(hours=1)},
            )
        configure({self.route: rule()})
        deal = self.world.accept()
        aggregate = lock_deal_aggregate(deal.pk)
        assert funding_refusal(aggregate, at=at) is None
        configure({self.route: rule(revision="new")})
        assert funding_refusal(aggregate, at=at) == "commercial_route_unavailable"

    @override_settings(COMMERCIAL_ROUTES_ENABLED=True)
    def test_claim_uses_frozen_terms_after_rule_is_removed(self):
        self.declare()
        deal = self.world.accept()
        now = timezone.now()
        deal.status = "picked_up"
        deal.funded_at = deal.pickup_confirmed_at = now
        deal.save(update_fields=["status", "funded_at", "pickup_confirmed_at"])
        configure({})
        assert routes.claim_limits(deal, now + timedelta(hours=24)) == 0
        args = dict(deal_id=deal.pk, actor=self.world.sender, kind="parcel_lost")
        with self.assertRaises(ProblemError):
            report_problem(**args, claim_eur_cents=6001)
        problem = report_problem(**args, claim_eur_cents=5000).problem
        assert routes.needs_claim_review(problem)
        assert problem.claim_outcome == "pending"
        deal.refresh_from_db()
        assert deal.status == "picked_up"
