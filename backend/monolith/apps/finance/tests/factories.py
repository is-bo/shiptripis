"""Shared fixtures for the Phase 3 financial tests.

`build_scenario` produces the smallest world in which real money can move: one
sender, one KYC-approved traveler, one active single-leg DRIVE journey between two
catalogue localities and one V1 delivery request between the same two places, with
its exact pickup and dropoff pins. From there a
test can run the genuine negotiation path — sender proposes, traveler accepts —
and get a real Deal with real terms, rather than a hand-assembled row that no
service would ever produce.

Everything here goes through the production services. That is the point: a test
that fabricates a Deal directly would pass while the acceptance path silently
stopped creating a balance obligation.
"""

from __future__ import annotations

import hashlib
import hmac
import json
import re
from contextlib import contextmanager
from dataclasses import dataclass
from datetime import timedelta
from decimal import Decimal

from django.conf import settings
from django.db.models import F, Value
from django.db.models.functions import Least
from django.utils import timezone

from apps.accounts.models import User
from apps.core.models import BusinessSettingsVersion
from apps.deals.models import Deal
from apps.kyc.models import KycSubmission
from apps.locations.models import Country, Location, Place
from apps.matching.models import Offer
from apps.matching.v1_services import accept_offer, create_sender_offer
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.trips.models import Journey, JourneyLeg

from apps.finance.models import PaymentAttempt, PaymentOrder, ScheduledJob
from apps.finance.policy import Phase3Policy, phase3_policy
from apps.finance.providers.mock import MOCK_WEBHOOK_SECRET, MockGateway
from apps.finance.sensitive_data import CCP_NUMBER_DIGITS, CCP_RIP_PREFIX


def ccp_rip(number: str, key: str = "00") -> str:
    """A synthetic CCP RIP that carries `number`, as Algérie Poste builds one.

    The key is not computed; the server checks the RIP's shape and that it
    carries the CCP number, not its key.
    """

    return CCP_RIP_PREFIX + number.lstrip("0").zfill(CCP_NUMBER_DIGITS) + key


def make_user(
    email: str, *, is_staff: bool = False, is_email_verified: bool = False
) -> User:
    return User.objects.create_user(
        username=email,
        email=email,
        password="Sup3rStrongPass!",
        full_name=email.split("@")[0],
        is_staff=is_staff,
        is_email_verified=is_email_verified,
    )


def make_location(
    label: str,
    latitude: str,
    longitude: str,
    *,
    owner: User | None = None,
    country_code: str = "DZ",
    canonical_place: Place | None = None,
) -> Location:
    return Location.objects.create(
        kind=Location.Kind.MAP_POINT,
        normalized_label=f"normalized {label}",
        public_label=label,
        private_label=f"private address {label}",
        city=label,
        country_code=country_code,
        latitude=Decimal(latitude),
        longitude=Decimal(longitude),
        coarse_latitude=Decimal(latitude).quantize(Decimal("0.1")),
        coarse_longitude=Decimal(longitude).quantize(Decimal("0.1")),
        provider="fixture-provider",
        provider_place_id=f"place-{label}",
        owner=owner,
        created_by=owner,
        canonical_place=canonical_place,
    )


def make_locality(
    label: str, latitude: str, longitude: str, *, country_code: str = "DZ"
) -> Place:
    country, _ = Country.objects.get_or_create(
        code=country_code,
        defaults={
            "name": country_code,
            "source": "test-fixture",
            "source_id": f"country-{country_code}",
            "source_version": "fixture",
        },
    )
    return Place.objects.create(
        country=country,
        place_type=Place.PlaceType.LOCALITY,
        source="test-fixture",
        source_id=f"locality-{country_code}-{label}-{Place.objects.count()}",
        source_version="fixture",
        name=label,
        latitude=Decimal(latitude),
        longitude=Decimal(longitude),
    )


def two_cities() -> tuple[Place, Place]:
    """Two catalogue cities, for a journey whose route the test never reads."""

    return (
        make_locality("Algiers", "36.753800", "3.058800"),
        make_locality("Oran", "35.697100", "-0.630800"),
    )


def place_for(location: Location) -> Location:
    """Give a fixture pin the catalogue locality every route endpoint now needs."""

    location.canonical_place = make_locality(
        location.city or location.public_label,
        str(location.latitude),
        str(location.longitude),
        country_code=location.country_code.upper(),
    )
    location.save(update_fields=["canonical_place"])
    return location


def approve_kyc(user: User, suffix: str) -> None:
    KycSubmission.objects.create(
        user=user,
        document_type=KycSubmission.DocumentType.PASSPORT,
        idempotency_key=f"{suffix:0<32}"[:32],
        front_image_key=f"kyc/{suffix}/front.jpg",
        status=KycSubmission.Status.APPROVED,
        reviewed_at=timezone.now(),
    )


@dataclass
class Scenario:
    sender: User
    traveler: User
    outsider: User
    admin: User
    journey: Journey
    leg: JourneyLeg
    delivery_request: DeliveryRequest
    policy: Phase3Policy

    #: Populated once `accept()` has run.
    offer: Offer | None = None
    deal: Deal | None = None

    def balance_order(self) -> PaymentOrder:
        assert self.deal is not None, "Call accept() first."
        return PaymentOrder.objects.get(
            deal=self.deal, purpose=PaymentOrder.Purpose.DEAL_BALANCE
        )

    def deposit_order(self) -> PaymentOrder | None:
        return (
            PaymentOrder.objects.filter(
                delivery_request=self.delivery_request,
                purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            )
            .exclude(status=PaymentOrder.Status.CANCELLED)
            .first()
        )

    def propose(self) -> Offer:
        self.offer = create_sender_offer(
            sender=self.sender,
            delivery_request=self.delivery_request,
            journey=self.journey,
            start_leg_id=self.leg.pk,
            end_leg_id=self.leg.pk,
        )
        return self.offer

    def accept(self) -> Deal:
        if self.offer is None:
            self.propose()
        accepted = accept_offer(pending_offer=self.offer, actor=self.traveler)
        self.deal = accepted.deal
        self.deal.refresh_from_db()
        self.delivery_request.refresh_from_db()
        return self.deal

    def accept_with_balance_due(self, shortfall: int = 625) -> Deal:
        """A partial staff refund makes a genuine remaining balance possible."""

        refund_posting_share(self.delivery_request, shortfall)
        deal = self.accept()
        assert deal.status == Deal.Status.PAYMENT_REQUIRED, deal.status
        assert self.balance_order().outstanding_eur_cents == shortfall
        return deal


def refund_posting_share(request, shortfall=625):
    from apps.finance.services import request_refund

    posting = PaymentOrder.objects.get(
        delivery_request=request, purpose=PaymentOrder.Purpose.POSTING_DEPOSIT
    )
    return request_refund(
        order_id=posting.pk, attempt_id=posting.attempts.get(status="succeeded", is_unapplied=False).pk,
        amount_eur_cents=shortfall, reason="admin", requested_by_id=None,
    )


def boost_order(delivery_request_id, actor_id, amount_eur_cents):
    """An order for a Boost paying the traveler `amount_eur_cents` more."""
    from apps.boosts.services import _request_policy, calculate_boost_reward, set_boost_intent

    policy = _request_policy(DeliveryRequest.objects.get(pk=delivery_request_id))
    pending = set_boost_intent(
        delivery_request_id=delivery_request_id, actor_id=actor_id,
        sender_cost_eur_cents=calculate_boost_reward(
            amount_eur_cents=amount_eur_cents, policy=policy
        ).sender_cost_eur_cents,
    )["pending_payment"]
    return PaymentOrder.objects.get(public_reference=pending["public_reference"])


def pay_boost(delivery_request_id, actor_id, amount_eur_cents):
    from apps.boosts.services import boost_state

    order = boost_order(delivery_request_id, actor_id, amount_eur_cents)
    source = PaymentAttempt.objects.get(pk=order.terms_snapshot["posting_attempt_id"])
    attempt = pending_test_capture(order, provider=source.provider, rate=source.fx_rate_micros)
    assert reconcile_test_capture(attempt) == "applied"
    return boost_state(
        delivery_request=DeliveryRequest.objects.get(pk=delivery_request_id), viewer_id=actor_id,
    )


def build_scenario(
    *,
    prefix: str = "fin",
    open_request: bool = True,
    places: tuple[Place, Place] | None = None,
    reward_eur_cents: int = 2_000,
) -> Scenario:
    """One sender, one traveler, one corridor, one matchable request.

    `open_request=True` publishes the request the way the server does: its
    fixed price is paid in full by card (`pay_posting_in_full`), so an accepted
    offer is funded at once. A posting-payment test passes `False` and drives
    publication through a real checkout instead.
    """

    at = timezone.now()
    # Posting and payout setup need a verified email (L18A).
    sender = make_user(f"{prefix}-sender@example.com", is_email_verified=True)
    traveler = make_user(f"{prefix}-traveler@example.com", is_email_verified=True)
    outsider = make_user(f"{prefix}-outsider@example.com")
    admin = make_user(f"{prefix}-admin@example.com", is_staff=True)
    approve_kyc(traveler, f"{prefix}-traveler")

    start_place, end_place = places or (
        make_locality(f"{prefix} start", "36.700000", "4.000000"),
        make_locality(f"{prefix} end", "36.800000", "4.200000"),
    )
    origin = make_location(
        f"{prefix} origin", "36.700000", "4.000000", canonical_place=start_place
    )
    destination = make_location(
        f"{prefix} destination", "36.800000", "4.200000", canonical_place=end_place
    )
    pickup = make_location(
        f"{prefix} pickup", "36.705000", "4.010000", owner=sender,
        canonical_place=start_place,
    )
    dropoff = make_location(
        f"{prefix} dropoff", "36.795000", "4.190000", owner=sender,
        canonical_place=end_place,
    )

    journey = Journey.objects.create(
        traveler=traveler,
        start_place=start_place,
        destination_place=end_place,
        start_location=origin,
        destination_location=destination,
        status=Journey.Status.ACTIVE,
        published_at=at,
    )
    leg = JourneyLeg.objects.create(
        journey=journey,
        position=0,
        mode=JourneyLeg.Mode.DRIVE,
        origin_place=start_place,
        destination_place=end_place,
        origin=origin,
        destination=destination,
        depart_at=at + timedelta(hours=2),
        arrive_at=at + timedelta(hours=8),
        capacity_kg=Decimal("20.00"),
        distance_meters=240_000,
    )
    delivery_request = DeliveryRequest.objects.create(
        sender=sender,
        kind=ParcelRequest.Kind.DELIVERY,
        status=ParcelRequest.Status.AWAITING_DEPOSIT,
        pickup_place=start_place,
        delivery_place=end_place,
        pickup_location=pickup,
        delivery_location=dropoff,
        ready_window_start=at,
        ready_window_end=at + timedelta(hours=10),
        deadline_at=at + timedelta(hours=30),
        actual_weight_kg=Decimal("2.00"),
        length_cm=Decimal("20"),
        width_cm=Decimal("20"),
        height_cm=Decimal("20"),
        declared_value_eur_cents=10_000,
        traveler_reward_eur_cents=reward_eur_cents,
        title="Phase 3 parcel",
        description="Safe test parcel",
        category=ParcelRequest.ItemType.DOCUMENTS,
        item_type=ParcelRequest.ItemType.DOCUMENTS,
        description_is_accurate=True,
        item_is_legal=True,
        no_prohibited_goods=True,
        declared_value_is_accurate=True,
        customs_responsibilities_understood=True,
    )
    from apps.finance import providers

    if providers.StripeGateway is SimulatedStripe and settings.PAYOUT_PROFILES_ENABLED:
        ready_for_test_eur(traveler)
    if open_request:
        pay_posting_in_full(delivery_request)
    return Scenario(
        sender=sender,
        traveler=traveler,
        outsider=outsider,
        admin=admin,
        journey=journey,
        leg=leg,
        delivery_request=delivery_request,
        policy=phase3_policy(),
    )


REQUEST_COPIED_FIELDS = (
    "pickup_place",
    "delivery_place",
    "pickup_location",
    "delivery_location",
    "ready_window_start",
    "ready_window_end",
    "deadline_at",
    "actual_weight_kg",
    "declared_value_eur_cents",
    "traveler_reward_eur_cents",
    "title",
    "description",
    "category",
    "item_type",
    "description_is_accurate",
    "item_is_legal",
    "no_prohibited_goods",
    "declared_value_is_accurate",
    "customs_responsibilities_understood",
)


def request_like(base: DeliveryRequest, **fields) -> DeliveryRequest:
    """Another current-shape request on `base`'s route, for tests that need many."""

    copied = {name: getattr(base, name) for name in REQUEST_COPIED_FIELDS}
    return DeliveryRequest.objects.create(
        kind=ParcelRequest.Kind.DELIVERY, **{"sender": base.sender, **copied, **fields}
    )


def active_settings() -> BusinessSettingsVersion:
    return BusinessSettingsVersion.objects.get(status="active")


def enable_test_chargily():
    """Activate DZD consent without importing provider credentials."""
    from copy import deepcopy
    from apps.core.tests.business_settings_seed import seed_business_settings

    version = seed_business_settings()
    policy = deepcopy(version.policy)
    policy["payments"]["providers"]["chargily_enabled"] = True
    policy["payments"]["chargily"]["new_checkouts_enabled"] = True
    BusinessSettingsVersion.objects.filter(pk=version.pk).update(policy=policy)
    return version


def posting_order_for(delivery_request: DeliveryRequest) -> PaymentOrder:
    """The request's posting payment order, priced and created as posting does (FP).

    The server's formula prices it. A request built straight in the database
    with its own reward keeps that reward as its fixed price, so a test can fix
    the amount it needs; one without a reward gets the formula's.
    """

    from dataclasses import replace

    from apps.core.business_settings import (
        calculate_offer_economics,
        get_active_business_settings,
    )
    from apps.finance.services import ensure_posting_deposit_order
    from apps.matching.posting_pricing import quote_posting_price

    settings_version = get_active_business_settings()
    price = quote_posting_price(
        delivery_request=delivery_request, settings_version=settings_version
    )
    reward = int(delivery_request.traveler_reward_eur_cents or 0)
    if reward and reward != price.traveler_reward_eur_cents:
        price = replace(
            price,
            traveler_reward_eur_cents=reward,
            economics=calculate_offer_economics(reward, settings_version),
        )
    else:
        DeliveryRequest.objects.filter(pk=delivery_request.pk).update(
            traveler_reward_eur_cents=price.traveler_reward_eur_cents
        )
        delivery_request.traveler_reward_eur_cents = price.traveler_reward_eur_cents
    return ensure_posting_deposit_order(delivery_request=delivery_request, price=price)


def pay_posting_in_full(
    delivery_request: DeliveryRequest, *, provider: str = "stripe", rate=260000000
) -> PaymentOrder:
    """Pay a request's fixed price before posting, which publishes it (FP).

    A request built straight in the database as `open` is put back to
    `awaiting_deposit` first, so publication happens the way the server does it.
    A payment for a request that is already published is refunded, exactly as
    in production, so this never pays twice.
    """

    order = posting_order_for(delivery_request)
    if delivery_request.status == ParcelRequest.Status.OPEN:
        ParcelRequest.objects.filter(pk=delivery_request.pk).update(
            status=ParcelRequest.Status.AWAITING_DEPOSIT
        )
    if order.status != PaymentOrder.Status.PAID:
        capture = pending_test_capture(order, provider=provider, rate=rate)
        assert reconcile_test_capture(capture) == "applied"
        order.refresh_from_db()
    delivery_request.refresh_from_db()
    return order


def refundable_deposit(prefix, *, provider="stripe", rate=260000000):
    """A captured posting payment that no deal has claimed."""

    scenario = build_scenario(prefix=prefix, open_request=False)
    order = pay_posting_in_full(scenario.delivery_request, provider=provider, rate=rate)
    return order.attempts.get(status=PaymentAttempt.Status.SUCCEEDED)


def pending_test_capture(order, *, provider, provider_mode="test", rate=260000000):
    from apps.finance.money import convert_eur_cents

    is_dzd = provider == "chargily"
    currency = "DZD" if is_dzd else "EUR"
    amount = order.outstanding_eur_cents
    return PaymentAttempt.objects.create(
        order=order, provider=provider, provider_mode=provider_mode,
        amount_eur_cents=amount, payment_currency=currency,
        provider_amount_minor=convert_eur_cents(amount, to_currency="DZD", rate_micros=rate) if is_dzd else amount,
        provider_amount_exponent=0 if is_dzd else 2,
        fx_rate_micros=rate if is_dzd else None,
        fx_settings_version=active_settings() if is_dzd else None,
        fx_source="test_business_settings" if is_dzd else "",
        fx_snapshot_at=timezone.now() if is_dzd else None,
        idempotency_key=f"capture-{order.pk}-{provider}-{PaymentAttempt.objects.count()}",
        status=PaymentAttempt.Status.CHECKOUT_PENDING,
    )


def reconcile_test_capture(attempt):
    from apps.finance.services import reconcile_attempt

    return reconcile_attempt(
        attempt_id=attempt.pk, outcome="succeeded", provider_payment_id=f"qa-{attempt.pk}",
        provider_amount_minor=attempt.provider_amount_minor,
        provider_currency=attempt.payment_currency,
    )


# --- mock provider webhook helpers -------------------------------------------


class SimulatedStripe(MockGateway):
    """The stateful test gateway answers on the Stripe/EUR adapter boundary."""

    name = "stripe"
    publishable_key = "pk_test_simulated"

    def create_checkout(self, request):
        from apps.finance.providers.base import CheckoutResult

        result = super().create_checkout(request)
        if request.card_page_url and result.checkout_url != request.card_page_url:
            result = CheckoutResult(
                provider_session_id=result.provider_session_id,
                checkout_url=request.card_page_url,
                provider_status=result.provider_status,
                expires_at=result.expires_at,
                raw=result.raw,
            )
            self._checkouts[request.idempotency_key] = result
        return result

    def card_page_session(self, provider_session_id: str):
        from apps.finance.providers.base import CardPageSession

        if provider_session_id in self._closed:
            return CardPageSession(status="expired")
        outcome = self._outcomes.get(provider_session_id)
        if outcome == "succeeded":
            return CardPageSession(status="complete")
        if outcome == "expired":
            return CardPageSession(status="expired")
        return CardPageSession(
            status="open", client_secret=f"{provider_session_id}_secret_sim"
        )


@contextmanager
def simulated_stripe_rail():
    from unittest.mock import patch

    from django.test import override_settings
    from apps.finance import providers

    with (
        override_settings(PAYOUT_PROFILES_ENABLED=True, STRIPE_CONNECT_ALLOWED_COUNTRIES=["FR"]),
        patch.object(providers, "StripeGateway", SimulatedStripe),
    ):
        yield


def ready_for_test_eur(traveler):
    from apps.finance.models import TravelerPayoutMethod
    from apps.finance.payout_profiles import set_preference

    existing = (
        TravelerPayoutMethod.objects.filter(traveler=traveler, currency="EUR")
        .select_related("current_version__stripe_account")
        .first()
    )
    if (
        existing is not None
        and existing.enabled
        and existing.current_version is not None
        and existing.current_version.stripe_account_id is not None
    ):
        return existing
    method = set_preference(
        actor=traveler,
        currency="EUR",
        enabled=True,
        country="FR",
        expected_revision=existing.revision if existing is not None else 0,
    )
    return attach_test_eur_account(method)


def attach_test_eur_account(method, *, mode="test"):
    from apps.finance.models import PayoutMethodVersion, StripePayoutAccount
    from .payout_execution_harness import CONTROLLER_SUMMARY, PLATFORM

    traveler = method.traveler
    account = StripePayoutAccount.objects.create(
        traveler=traveler, platform_id=PLATFORM, provider_account_id=f"acct_test_{traveler.pk}",
        provider_mode=mode, declared_country="FR", verified_country="FR",
        creation_operation_key=f"eur-test-{traveler.pk}", status="ready",
        transfers_status="active", payouts_enabled=True, details_submitted=True,
        eur_bank_present=True, default_currency="eur", external_account_id=f"ba_test_{traveler.pk}",
        payout_schedule_interval="manual", controller_summary=CONTROLLER_SUMMARY,
        readiness_checked_at=timezone.now(),
    )
    version = PayoutMethodVersion.objects.create(
        method=method, sequence=2, rail="stripe_transfer", currency="EUR",
        country="FR", stripe_account=account, policy_version="payout_profile_v1",
        consent_at=timezone.now(), created_by=traveler,
    )
    method.current_version = version
    method.status = "ready"
    method.save(update_fields=["current_version", "status"])
    return method


def settle_test_eur(payout):
    """Run the two Stripe stages against the synthetic Connect adapter."""
    from django.test import override_settings
    from apps.finance.models import StripePayoutAccount
    from apps.finance.payout_execution import execute_payout
    from apps.finance.payout_reconciliation import reconcile_payout
    from .payout_execution_harness import FakeConnect, H3_SETTINGS, authorise_auto_stripe

    authorise_auto_stripe()
    StripePayoutAccount.objects.filter(pk=payout.stripe_account_id).update(
        readiness_checked_at=timezone.now(),
    )
    gateway = FakeConnect(
        balance_available=payout.amount_eur_cents, reference_prefix=f"qa_{payout.pk}_",
    )
    with override_settings(**H3_SETTINGS):
        execute_payout(payout.pk, gateway=gateway)
        execute_payout(payout.pk, gateway=gateway)
        gateway.payout_status = "paid"
        reconcile_payout(payout_id=payout.pk, gateway=gateway)
    payout.refresh_from_db()
    return payout


def claim(job: ScheduledJob) -> ScheduledJob:
    """`job` claimed now, as the worker claims it once it is due (R4).

    Brought due first, so a later `run_at` does not read as a wake.
    """

    now = timezone.now()
    claimed = ScheduledJob.objects.filter(
        pk=job.pk, status=ScheduledJob.Status.PENDING
    ).update(
        status=ScheduledJob.Status.RUNNING,
        run_at=Least(F("run_at"), Value(now)),
        locked_at=now,
        locked_by="test",
    )
    assert claimed == 1, "Only a pending job can be claimed."
    return ScheduledJob.objects.get(pk=job.pk)


def mock_event_body(
    *,
    event_id: str,
    outcome: str,
    session_id: str = "",
    payment_id: str = "",
    reference: str = "",
    amount: int | None = None,
    currency: str = "EUR",
    event_type: str = "checkout.updated",
    guest_email: str = "",
    failure_code: str = "",
) -> bytes:
    return json.dumps(
        {
            "id": event_id,
            "type": event_type,
            "outcome": outcome,
            "data": {
                "session_id": session_id,
                "payment_id": payment_id,
                "reference": reference,
                "amount": amount,
                "currency": currency,
                "guest_email": guest_email,
                "failure_code": failure_code,
            },
        },
        separators=(",", ":"),
    ).encode("utf-8")


def mock_signature(raw_body: bytes, *, secret: str = MOCK_WEBHOOK_SECRET) -> str:
    return hmac.new(secret.encode("utf-8"), raw_body, hashlib.sha256).hexdigest()


def succeed_attempt(
    attempt: PaymentAttempt,
    *,
    event_id: str | None = None,
    amount_minor: int | None = None,
) -> bytes:
    """Build a signed mock 'paid' event for one attempt."""

    return mock_event_body(
        event_id=event_id or f"evt_{attempt.pk}_paid",
        outcome="succeeded",
        session_id=attempt.provider_session_id,
        payment_id=(
            f"pi_{attempt.provider_session_id}" if attempt.provider == "stripe"
            else f"{attempt.provider_session_id}_pi"
        ),
        reference=str(attempt.order.public_reference),
        amount=(
            amount_minor
            if amount_minor is not None
            else int(attempt.provider_amount_minor)
        ),
        currency=attempt.payment_currency,
        event_type="checkout.paid",
    )


def open_mock_checkout(order: PaymentOrder, **kwargs) -> PaymentAttempt:
    """Start a real checkout on the test rail and return the attempt."""

    from apps.finance import providers
    from apps.finance.services import start_checkout

    session = start_checkout(
        order_id=order.pk,
        provider="stripe" if providers.StripeGateway is SimulatedStripe else "mock",
        actor_id=kwargs.pop("actor_id", order.owner_id),
        **kwargs,
    )
    return session.attempt


def deliver_mock_webhook(client, raw_body: bytes, *, signature: str | None = None):
    """POST a signed mock provider event through the real webhook endpoint.

    Deliberately the HTTP path, not a direct service call: signature
    verification, raw-body handling and the idempotency insert are part of what
    is under test.
    """

    from django.urls import reverse

    from apps.finance import providers

    return client.post(
        reverse("finance-webhook-stripe" if providers.StripeGateway is SimulatedStripe else "finance-webhook-mock"),
        data=raw_body,
        content_type="application/json",
        HTTP_X_MOCK_SIGNATURE=(
            signature if signature is not None else mock_signature(raw_body)
        ),
    )


def deliver_stripe_dispute(client, attempt, dispute_id: str, status: str, event_type: str):
    """POST a signed Stripe dispute event about `attempt`'s charge through the real webhook.

    Only the network edges are substituted: the real Stripe adapter verifies a
    real signature, and Stripe answers the handler's own dispute read with
    `status`.
    """

    import time
    import uuid
    from unittest.mock import Mock, patch

    from django.urls import reverse

    from apps.finance.providers.stripe import StripeGateway

    secret = "whsec_dispute_test"
    dispute = {
        "id": dispute_id,
        "object": "dispute",
        "charge": attempt.provider_charge_id,
        "payment_intent": attempt.provider_payment_id,
        "amount": attempt.provider_amount_minor,
        "currency": attempt.payment_currency.lower(),
        "status": status,
        "livemode": False,
    }
    body = json.dumps(
        {
            "id": f"evt_{uuid.uuid4().hex}",
            "object": "event",
            "type": event_type,
            "livemode": False,
            "data": {"object": dispute},
        }
    ).encode()
    stamp = int(time.time())
    digest = hmac.new(
        secret.encode(), f"{stamp}.".encode() + body, hashlib.sha256
    ).hexdigest()
    gateway = StripeGateway(secret_key="sk_test_dispute", webhook_secret=secret)
    stripe = Mock(retrieve_dispute=Mock(return_value=dispute))
    with (
        patch("apps.finance.webhooks.get_gateway", return_value=gateway),
        patch("apps.finance.payout_provider_events.get_connect_gateway", return_value=stripe),
    ):
        response = client.post(
            reverse("finance-webhook-stripe"),
            data=body,
            content_type="application/json",
            HTTP_STRIPE_SIGNATURE=f"t={stamp},v1={digest}",
        )
    assert response.status_code == 200, response.content


def pay_order_with_mock(client, order: PaymentOrder, **kwargs) -> PaymentAttempt:
    """Open a checkout and settle it through a signed provider event."""

    attempt = open_mock_checkout(order, **kwargs)
    response = deliver_mock_webhook(client, succeed_attempt(attempt))
    assert response.status_code == 200, response.content
    attempt.refresh_from_db()
    return attempt


def visible_page_text(html: str) -> str:
    """What a reader of a rendered page can actually see, as one line.

    Styles, inline icons and markup are dropped first. A privacy assertion
    that searched the raw HTML for a primary key like ``12`` would trip on a
    CSS size or an SVG coordinate and say nothing about disclosure.
    """

    text = re.sub(r"<style\b.*?</style>", " ", html, flags=re.S | re.I)
    text = re.sub(r"<svg\b.*?</svg>", " ", text, flags=re.S | re.I)
    text = re.sub(r"<!--.*?-->", " ", text, flags=re.S)
    text = re.sub(r"<[^>]+>", " ", text)
    # Directional isolates and marks are invisible; a reader never sees them.
    text = re.sub("[‎‏⁦-⁩]", "", text)
    return re.sub(r"\s+", " ", text).strip()


def assert_page_withholds(html: str, *secrets: str) -> None:
    """None of `secrets` appears as a word in the page's visible text or markup.

    Numbers are matched as whole tokens, so an id ``1`` is not "found" inside
    ``€15``; anything else is matched as a plain substring of the raw HTML too,
    which also covers attributes and hidden inputs.
    """

    text = visible_page_text(html)
    for secret in secrets:
        secret = str(secret)
        if secret.isdigit():
            assert not re.search(rf"(?<![\d.,]){secret}(?![\d.,])", text), secret
        else:
            assert secret not in html, secret

