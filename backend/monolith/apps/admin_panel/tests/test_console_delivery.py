import pytest

from django.test import TestCase, override_settings
from django.urls import reverse

from apps.admin_panel.console_operations import STAGES, with_delivery_state
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.deals.models import Deal
from apps.discovery.tests.support import STATIC_STORES
from apps.finance.models import PaymentAttempt
from apps.finance.tests.payout_execution_harness import H3_SETTINGS
from apps.problems.models import ShipmentProblem
from apps.problems.tests.test_l9a_problems import ProblemWorld


pytestmark = pytest.mark.usefixtures("simulated_stripe")


@override_settings(STORAGES=STATIC_STORES)
class DeliveryConsoleTests(ProblemWorld, TestCase):
    def setUp(self):
        self.build_problem_world()
        self.ops = self.staff_user("delivery-ops@example.com", "ops")
        self.finance = self.staff_user("delivery-finance@example.com", "finance")
        self.url = reverse("admin_console:deal-detail", args=(self.deal.pk,))

    def test_direct_tabs_and_filtered_return(self):
        staff_login(self.client, self.ops)
        page = self.client.get(
            self.url, {"q": "parcel", "page": "2", "next": "https://example.org"}
        )
        assert page.status_code == 200
        assert "q=parcel&amp;page=2" in page.content.decode()
        assert "https://example.org" not in page.content.decode()
        parcel_url = reverse(
            "admin_console:request-detail", args=(self.deal.delivery_request_id,)
        )
        assert f'href="{parcel_url}"' in page.content.decode()
        trip_url = reverse("admin_console:journey-detail", args=(self.deal.journey_id,))
        assert f'href="{trip_url}"' in page.content.decode()
        assert "Payments" not in page.content.decode().split('aria-label="Delivery sections"', 1)[1].split("</nav>", 1)[0]
        assert self.client.get(self.url, {"tab": "payments"}).status_code == 403
        assert self.client.get(self.url, {"tab": "unknown"}).status_code == 404
        assert self.client.get(self.url, {"tab": "cases"}).status_code == 200
        staff_login(self.client, self.finance)
        payments = self.client.get(self.url, {"tab": "payments"})
        assert payments.status_code == 200
        order = self.deal.payment_orders.get()
        attempt = PaymentAttempt.objects.create(
            order=order,
            provider="stripe",
            provider_mode="test",
            amount_eur_cents=100,
            payment_currency="EUR",
            provider_amount_minor=100,
            idempotency_key="delivery-link-test",
        )
        payments = self.client.get(self.url, {"tab": "payments"})
        link = reverse("admin_console:payment-detail", args=(attempt.pk,))
        assert f'href="{link}"' in payments.content.decode()
        assert "€1.00" in payments.content.decode()
        assert str(order.public_reference) in payments.content.decode()
        assert self.sender.email in page.content.decode()
        assert self.traveler.email in page.content.decode()
        assert f"Parcel {self.deal.delivery_request_id}" in page.content.decode()

    def test_stage_annotations_do_not_load_code_material(self):
        deal = with_delivery_state(Deal.objects.filter(pk=self.deal.pk)).get()
        for code in deal.prefetched_live_handover_codes:
            assert "code_hash" in code.get_deferred_fields()
            assert "sealed_code" in code.get_deferred_fields()
        assert deal.stage in STAGES

    def test_delivery_stages(self):
        def stage():
            return with_delivery_state(Deal.objects.filter(pk=self.deal.pk)).get().stage

        ShipmentProblem.objects.filter(deal=self.deal).delete()
        Deal.objects.filter(pk=self.deal.pk).update(
            delivery_confirmed_at=None, protection_ends_at=None
        )
        for status, expected in (
            ("offer_accepted", "Awaiting confirmation"),
            ("payment_required", "Awaiting confirmation"),
            ("payment_failed", "Awaiting confirmation"),
            ("funded", "Awaiting confirmation"),
            ("pickup_ready", "To collect"),
            ("picked_up", "With the traveler"),
            ("in_transit", "With the traveler"),
            ("delivery_ready", "With the traveler"),
            ("delivery_confirmed", "Delivered"),
            ("protection_window", "Delivered"),
            ("completed", "Delivered"),
            ("disputed", "Issue"),
            ("cancelled", "Closed"),
            ("expired", "Closed"),
            ("refunded", "Closed"),
            ("partially_refunded", "Closed"),
        ):
            with self.subTest(status):
                Deal.objects.filter(pk=self.deal.pk).update(status=status)
                assert stage() == expected
                problem = ShipmentProblem.objects.create(
                    deal=self.deal, reported_by=self.sender,
                    reporter_role=ShipmentProblem.Role.SENDER,
                    kind=ShipmentProblem.Kind.PARCEL_DAMAGED,
                )
                assert stage() == ("Closed" if expected == "Closed" else "Issue")
                problem.delete()

    def test_the_list_opens_exactly_the_stage_it_counts(self):
        staff_login(self.client, self.ops)
        listing = reverse("admin_console:deals")
        tabs = self.client.get(listing).context["tabs"]
        assert [tab["label"] for tab in tabs] == ["All", *STAGES]
        assert tabs[0]["count"] == Deal.objects.count() == sum(tab["count"] for tab in tabs[1:])
        for tab in tabs:
            page = self.client.get(listing + tab["url"])
            assert len(page.context["table"]["rows"]) == tab["count"], tab["label"]


@pytest.mark.django_db
@override_settings(**H3_SETTINGS,
                   STRIPE_WEBHOOK_SECRET="whsec_j2_h5_fixture", STORAGES=STATIC_STORES)
def test_paid_boost_delivery_parity(client):
    from apps.core.tests.business_settings_seed import seed_business_settings
    from apps.deals.models import DealEvent
    from apps.disputes.models import Dispute
    from unittest.mock import patch
    from apps.finance.tests.test_j2_h5_regression import _build_world
    from apps.finance.tests.factories import make_user
    from apps.admin_panel.permissions import assign_admin_roles

    seed_business_settings()
    with patch("apps.finance.tests.test_j2_h5_regression._give_traveler_a_eur_payout_route"):
        scenario, deal, balance, _ = _build_world()
    finance = make_user("boost-finance@example.com", is_staff=True)
    assign_admin_roles(finance, ["finance"])
    DealEvent.objects.create(deal=deal, kind=DealEvent.Kind.PICKUP_CONFIRMED, actor=scenario.traveler)
    dispute = Dispute.objects.create(
        deal=deal, opened_by=scenario.sender, opened_by_role=Dispute.OpenedByRole.SENDER,
        category=Dispute.Category.DAMAGED, reason_text="Damaged",
    )
    staff_login(client, finance)
    url = reverse("admin_console:deal-detail", args=(deal.pk,))
    overview = client.get(url)
    assert overview.status_code == 200
    body = overview.content.decode()
    assert scenario.sender.email in body and scenario.traveler.email in body
    assert reverse("admin_console:request-detail", args=(deal.delivery_request_id,)) not in body
    assert reverse("admin_console:journey-detail", args=(deal.journey_id,)) not in body
    tracking = client.get(url, {"tab": "tracking"}).content.decode()
    assert scenario.traveler.email in tracking
    payments = client.get(url, {"tab": "payments"}).content.decode()
    terms = deal.terms
    assert terms.boost_amount_minor > 0
    from apps.core.admin_display import format_eur
    for amount in (terms.traveler_total_minor, terms.platform_total_minor, terms.sender_total_with_boost_minor):
        assert format_eur(amount) in payments
    assert "This credit is not another charge" in payments
    assert str(balance.public_reference) in payments
    cases = client.get(url, {"tab": "cases"}).content.decode()
    assert str(dispute.public_reference) in cases
    assert reverse("admin_console:dispute-detail", args=(dispute.pk,)) in cases
    listing = client.get(reverse("admin_console:deals"))
    assert listing.status_code == 200
    # The list shows what the sender pays; the split is on the Payments tab above.
    assert format_eur(terms.sender_total_with_boost_minor) in listing.content.decode()
