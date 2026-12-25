"""Full account deletion: refusing new work across routes, services, counterparties, discovery and stale tokens."""

from __future__ import annotations

import base64
import json
from datetime import timedelta

import pytest
from django.core.cache import cache
from django.test import Client, SimpleTestCase, TestCase, override_settings
from django.urls import URLPattern, URLResolver, get_resolver, reverse
from django.utils import timezone
from rest_framework.exceptions import PermissionDenied
from rest_framework.test import APIClient
from rest_framework.views import APIView

from apps.accounts import photos
from apps.accounts.deletion import confirm_leaving, sweep_leaving_accounts
from apps.accounts.models import User
from apps.accounts.permissions import (
    ACCOUNT_DELETION_RESTRICTED,
    AccountNotLeavingToWrite,
    TermsAcceptedToWrite,
)
from apps.accounts.tests.test_p3a_profile_photos import StoreRecorder, png, upload
from apps.core.models import RetentionHold
from apps.core.tests.l10_world import DRIVE, AcceptanceWorld, api
from apps.discovery import interest, listings, profiles
from apps.discovery.alerts import handle_route_alert_fanout
from apps.discovery.models import PublicProfile, RouteAlert
from apps.discovery.tests.support import STATIC_STORES
from apps.finance.models import PaymentOrder
from apps.finance.services import (
    GuestLinkInvalid,
    create_guest_link,
    start_checkout,
)
from apps.finance.tests.test_guest_payment import _enable_mock
from apps.matching import v1_services
from apps.matching.discovery import (
    compatible_journeys_for_request,
    compatible_requests_for_journey,
    phase2_policy,
)
from apps.matching.models import Match, Offer
from apps.notifications.models import Notification
from apps.notifications.tests.factories import signed_in
from apps.trips.services import publish_journey

pytestmark = pytest.mark.usefixtures("simulated_stripe")

PASSWORD = "Correct-horse-42"

PAYOUT_KEYS = {
    "PAYOUT_DATA_KEYRING": json.dumps({"k1": base64.b64encode(b"e" * 32).decode()}),
    "PAYOUT_DATA_ACTIVE_KEY_ID": "k1",
    "PAYOUT_ACCOUNT_FINGERPRINT_KEY": base64.b64encode(b"f" * 32).decode(),
}


def _member_unsafe_routes() -> dict[str, tuple[type[APIView], tuple[str, ...]]]:
    """Walk the URL tree and return every member API route with an unsafe method."""

    def walk(patterns, prefix=""):
        for pattern in patterns:
            if isinstance(pattern, URLResolver):
                yield from walk(pattern.url_patterns, prefix + str(pattern.pattern))
            elif isinstance(pattern, URLPattern):
                yield prefix + str(pattern.pattern), pattern.callback

    found: dict[str, tuple[type[APIView], tuple[str, ...]]] = {}
    for route, callback in walk(get_resolver().url_patterns):
        if not route.startswith("api/"):
            continue
        if route.startswith(("api/admin/", "api/payments/webhooks/")):
            continue
        view_cls = getattr(callback, "cls", None) or getattr(callback, "view_class", None)
        if view_cls is None or not issubclass(view_cls, APIView):
            continue
        methods = tuple(
            m.upper() for m in ("post", "put", "patch", "delete") if hasattr(view_cls, m)
        )
        if not methods:
            continue
        # Preserve duplicates by path (some paths have two names pointing at the same view).
        found[route] = (view_cls, methods)
    return found


#: Member API routes whose unsafe non-DELETE writes start new activity -> MUST carry AccountNotLeavingToWrite.
REFUSED_WHILE_LEAVING: frozenset[str] = frozenset(
    {
        "api/me",
        "api/me/photo",
        "api/locations",
        "api/parcels/delivery/v1",
        "api/parcels/<int:pk>",
        "api/parcels/media",
        "api/parcels/proofs",
        "api/parcels/<int:pk>/media",
        "api/parcels/<int:pk>/boost",
        "api/journeys",
        "api/journeys/<int:pk>",
        "api/journeys/<int:pk>/publish",
        "api/journeys/<int:pk>/auto-publish",
        "api/journeys/<int:pk>/resume",
        "api/journeys/<int:journey_pk>/legs/<int:leg_pk>/proof",
        "api/matches/propose",
        "api/offers/<int:pk>/confirm-total",
        "api/offers/<int:pk>/accept",
        "api/payments/orders/<uuid:reference>/checkout",
        "api/payments/orders/<uuid:reference>/guest-link",
        "api/discovery/requests/<int:pk>/interest",
        "api/discovery/profile/me",
        "api/discovery/alerts",
    }
)

#: Member API routes with unsafe methods intentionally ALLOWED while leaving
#: (auth, deletion itself, cancelling/finishing deliveries, handover, problems,
#: disputes, ratings, chat, support, payout setup, notifications, reports, blocks,
#: read-only POST quotes, and DELETE-only endpoints).
ALLOWED_WHILE_LEAVING: frozenset[str] = frozenset(
    {
        # Auth & account lifecycle
        "api/auth/sign-up",
        "api/auth/sign-in",
        "api/auth/sign-out",
        "api/auth/refresh",
        "api/auth/oauth/google",
        "api/auth/oauth/apple",
        "api/auth/password/reset/request",
        "api/auth/password/reset/confirm",
        "api/auth/verify-email",
        "api/auth/verify-email/resend",
        "api/me/deletion",
        "api/me/terms",
        # Read-only quote POSTs
        "api/parcels/pricing-quote",
        "api/matches/quote",
        # Cancelling/closing & existing delivery operations
        "api/parcels/<int:pk>/cancel",
        "api/journeys/<int:pk>/cancel",
        "api/journeys/<int:pk>/pause",
        "api/journeys/reminder-answer",
        "api/journeys/<int:journey_pk>/legs/<int:leg_pk>/progress",
        "api/journeys/<int:pk>/progress/<int:progress_pk>/retract",
        "api/journeys/<int:journey_pk>/legs/<int:leg_pk>/estimate",
        "api/journeys/<int:journey_pk>/legs/<int:leg_pk>/progress/snooze",
        "api/journeys/<int:pk>/schedule-changes",
        "api/journeys/<int:pk>/schedule-changes/preview",
        "api/journeys/<int:pk>/schedule-changes/<int:change_pk>/withdraw",
        "api/deals/<int:pk>/schedule-change/<slug:action>",
        "api/matches/<int:pk>/cancel",
        "api/offers/<int:pk>/decline",
        "api/offers/<int:pk>/withdraw",
        "api/deals/<int:pk>/recipient",
        "api/deals/<int:pk>/cancel",
        "api/deals/<int:pk>/handover/pickup-code/rotate",
        "api/deals/<int:pk>/handover/delivery-code/rotate",
        "api/deals/<int:pk>/handover/pickup",
        "api/deals/<int:pk>/handover/delivery",
        "api/deals/<int:pk>/handover/difference",
        "api/deals/<int:pk>/handover/difference/<int:difference_id>/answer",
        "api/deals/<int:pk>/handover/difference/<int:difference_id>/withdraw",
        "api/deals/<int:pk>/problems",
        "api/deals/<int:pk>/problems/<int:problem_id>/photo",
        "api/deals/<int:pk>/disputes",
        "api/disputes/<int:pk>/evidence",
        "api/deals/<int:pk>/ratings",
        "api/ratings/<int:pk>/reports",
        # Payout setup/correction & guest link revoke/guest surface
        "api/payouts/proofs",
        "api/payouts/methods",
        "api/payouts/profiles/dzd",
        "api/payouts/profiles/eur-manual",
        "api/payouts/methods/stripe/onboarding",
        "api/payouts/methods/stripe/refresh",
        "api/payouts/methods/stripe/dashboard",
        "api/payouts/<uuid:reference>/confirm-destination",
        "api/payments/orders/<uuid:reference>/guest-link/revoke",
        "api/payments/guest/<str:token>/checkout",
        # Notifications, chat, blocks, reports, support, DELETE-only alert
        "api/notifications/read-all",
        "api/notifications/devices",
        "api/notifications/devices/unregister",
        "api/notifications/preferences",
        "api/parcels/<int:pk>/traveler-alerts",
        "api/notifications/<int:pk>/read",
        "api/matches/<int:pk>/chat/messages",
        "api/chat/messages/<int:pk>/report",
        "api/matches/<int:pk>/block",
        "api/me/blocks/<int:user_id>",
        "api/support/messages",
        "api/support/messages/<int:pk>/evidence",
        "api/discovery/reports",
        "api/discovery/blocks",
        "api/discovery/alerts/<int:pk>",
    }
)


class MemberRouteAuditTests(SimpleTestCase):
    """Every member API route with an unsafe method must be explicitly classified."""

    def test_every_member_unsafe_route_is_classified_and_enforces_leaving_gate(self):
        routes = _member_unsafe_routes()
        assert not (REFUSED_WHILE_LEAVING & ALLOWED_WHILE_LEAVING)
        classified = REFUSED_WHILE_LEAVING | ALLOWED_WHILE_LEAVING
        unclassified = sorted(set(routes) - classified)
        stale = sorted(classified - set(routes))
        assert not unclassified, f"Unclassified member unsafe routes: {unclassified}"
        assert not stale, f"Routes removed from URLconf still listed: {stale}"

        for route in sorted(REFUSED_WHILE_LEAVING):
            view_cls, _methods = routes[route]
            perms = tuple(getattr(view_cls, "permission_classes", ()))
            assert AccountNotLeavingToWrite in perms, (
                f"{route} ({view_cls.__name__}) must include AccountNotLeavingToWrite"
            )
            if TermsAcceptedToWrite in perms:
                assert perms.index(AccountNotLeavingToWrite) < perms.index(TermsAcceptedToWrite), (
                    f"{route} ({view_cls.__name__}) must place AccountNotLeavingToWrite BEFORE TermsAcceptedToWrite"
                )

        for route in sorted(ALLOWED_WHILE_LEAVING):
            view_cls, _methods = routes[route]
            perms = tuple(getattr(view_cls, "permission_classes", ()))
            assert AccountNotLeavingToWrite not in perms, (
                f"{route} ({view_cls.__name__}) is listed as allowed while leaving but carries AccountNotLeavingToWrite"
            )


@override_settings(STORAGES=STATIC_STORES, **PAYOUT_KEYS)
class RestrictedCallerCounterpartyAndServiceTests(AcceptanceWorld, TestCase):
    """Restricted caller, restricted counterparty, direct services, discovery, stale tokens."""

    def setUp(self):
        cache.clear()
        self.build_acceptance_world()
        self.sender.set_password(PASSWORD)
        self.sender.save(update_fields=("password",))
        self.traveler.set_password(PASSWORD)
        self.traveler.save(update_fields=("password",))

    def _make_leaving(self, user: User) -> RetentionHold:
        hold = RetentionHold.objects.create(user=user, reference=f"HOLD-{user.pk}")
        confirm_leaving(user)
        user.refresh_from_db()
        return hold

    def _ready_trip_and_parcel(self):
        depart = self.now + timedelta(hours=6)
        journey = self.post_trip(
            [self.leg_payload(DRIVE, self.algiers, self.setif, depart, hours=3)]
        )
        self.publish(journey)
        leg = journey.legs.get()
        parcel = self.post_parcel(
            self.algiers,
            self.setif,
            ready_from=depart - timedelta(hours=2),
            ready_until=depart + timedelta(minutes=30),
            deliver_by=depart + timedelta(hours=12),
        )
        self.pay_deposit(parcel)
        return journey, leg, parcel

    def test_every_refused_http_route_answers_403_account_deletion_restricted_before_terms(self):
        # Also test without terms accepted so we prove AccountNotLeavingToWrite runs BEFORE TermsAcceptedToWrite.
        User.objects.filter(pk=self.sender.pk).update(terms_version="")
        self.sender.refresh_from_db()
        self._make_leaving(self.sender)
        client = api(self.sender)
        fake_uuid = "00000000-0000-0000-0000-000000000000"

        cases = (
            ("patch", reverse("me")),
            ("put", reverse("me-photo")),
            ("post", reverse("locations-list-create")),
            ("post", reverse("parcels-delivery-v1-create")),
            ("patch", reverse("parcels-detail", args=[1])),
            ("post", reverse("parcels-item-photo-stage")),
            ("post", reverse("parcels-proof-stage")),
            ("post", reverse("parcels-media-upload", args=[1])),
            ("put", reverse("boosts-intent", args=[1])),
            ("post", reverse("journeys-list-create")),
            ("patch", reverse("journeys-detail", args=[1])),
            ("post", reverse("journeys-publish", args=[1])),
            ("post", reverse("journeys-resume", args=[1])),
            ("post", reverse("journey-leg-proof-create", args=[1, 1])),
            ("post", reverse("matches-propose-v1")),
            ("post", reverse("offers-confirm-total", args=[1])),
            ("post", reverse("offers-accept", args=[1])),
            ("post", reverse("finance-order-checkout", args=[fake_uuid])),
            ("post", reverse("finance-order-guest-link", args=[fake_uuid])),
            ("post", reverse("discovery-request-interest", args=[1])),
            ("put", reverse("discovery-profile-me")),
            ("post", reverse("discovery-alerts")),
        )
        for method, url in cases:
            with self.subTest(method=method, url=url):
                resp = getattr(client, method)(url, {}, format="json")
                assert resp.status_code == 403, (method, url, resp.status_code, resp.data)
                assert resp.data["code"] == ACCOUNT_DELETION_RESTRICTED, (method, url, resp.data)

        # Reads and DELETE stay allowed.
        assert client.get(reverse("me")).status_code == 200
        assert client.get(reverse("me-deletion")).status_code == 200
        assert client.delete(reverse("me-photo")).status_code == 204

    def test_leaving_member_keeps_access_to_deliveries_support_and_reads(self):
        journey, leg, parcel = self._ready_trip_and_parcel()
        deal = self.accept(self.propose(parcel, journey, leg, leg))
        self.pay_balance(deal)
        self._make_leaving(self.sender)

        client = api(self.sender)
        assert client.get(reverse("deals-detail", args=[deal.pk])).status_code == 200
        assert client.get(reverse("parcels-detail", args=[parcel.pk])).status_code == 200
        # Support message allowed while leaving.
        support_resp = client.post(
            reverse("support-messages"),
            {"body": "Help with my delivery", "client_message_id": "11111111-1111-4111-8111-111111111111"},
            format="json",
        )
        assert support_resp.status_code in (200, 201), support_resp.data
        # Chat on ongoing delivery allowed while leaving.
        chat_resp = client.post(
            reverse("chat-messages", args=[deal.match_id]),
            {"body": "See you at pickup"},
            format="json",
        )
        assert chat_resp.status_code in (200, 201), chat_resp.data
        # Problem report allowed while leaving.
        problem_resp = client.post(
            reverse("deal-problems", args=[deal.pk]),
            {"kind": "other", "note": "Delay"},
            format="json",
        )
        assert problem_resp.status_code == 201, problem_resp.data

    def test_restricted_counterparty_refused_on_propose_interest_accept_and_guest_pay(self):
        _enable_mock()
        journey, leg, parcel = self._ready_trip_and_parcel()
        offer_data = self.propose(parcel, journey, leg, leg)
        offer = Offer.objects.get(pk=offer_data["id"])

        # 1. Leaving sender -> non-leaving traveler cannot accept offer or express interest.
        self._make_leaving(self.sender)
        assert api(self.traveler).post(
            reverse("offers-accept", args=[offer.pk]), {}, format="json"
        ).status_code in (400, 403, 409)
        interest_resp = api(self.traveler).post(
            reverse("discovery-request-interest", args=[parcel.pk]),
            {"journey_id": journey.pk},
            format="json",
        )
        assert interest_resp.status_code == 404

        # Guest payment link for a leaving owner's order: normal unavailable, NEVER reveals deletion.
        # Create a fresh sender, issue guest link BEFORE leaving, then mark owner leaving.
        payer_owner = self.person("guest-owner@example.com")
        self.sender = payer_owner
        parcel2 = self.post_parcel(
            self.algiers,
            self.setif,
            ready_from=leg.depart_at - timedelta(hours=2),
            ready_until=leg.depart_at + timedelta(minutes=30),
            deliver_by=leg.depart_at + timedelta(hours=12),
        )
        order2 = PaymentOrder.objects.get(
            delivery_request=parcel2, purpose=PaymentOrder.Purpose.POSTING_DEPOSIT
        )
        issued = create_guest_link(order_id=order2.pk, actor_id=payer_owner.pk, label="Relative")
        self._make_leaving(payer_owner)

        guest_api_get = APIClient().get(reverse("finance-guest-payment", args=[issued.token]))
        assert guest_api_get.status_code in (404, 410)
        assert ACCOUNT_DELETION_RESTRICTED not in str(guest_api_get.data)
        assert "delet" not in str(guest_api_get.data).lower()

        guest_api_post = APIClient().post(
            reverse("finance-guest-checkout", args=[issued.token]),
            {"provider": "stripe", "email": "rel@example.com", "accept_terms": True},
            format="json",
        )
        assert guest_api_post.status_code in (404, 410)
        assert ACCOUNT_DELETION_RESTRICTED not in str(guest_api_post.data)

        guest_page_get = Client().get(f"/pay/guest/{issued.token}")
        assert "no longer active" in guest_page_get.content.decode()
        assert "delet" not in guest_page_get.content.decode().lower()

        guest_page_post = Client().post(
            f"/pay/guest/{issued.token}",
            {"provider": "stripe", "email": "rel@example.com", "accept_terms": "1"},
        )
        assert "no longer active" in guest_page_post.content.decode()

        # 2. Leaving traveler -> non-leaving sender cannot propose to their trip.
        sender3 = self.person("sender3@example.com")
        self.sender = sender3
        parcel3 = self.post_parcel(
            self.algiers,
            self.setif,
            ready_from=leg.depart_at - timedelta(hours=2),
            ready_until=leg.depart_at + timedelta(minutes=30),
            deliver_by=leg.depart_at + timedelta(hours=12),
        )
        self.pay_deposit(parcel3)
        self._make_leaving(self.traveler)
        propose_resp = api(sender3).post(
            reverse("matches-propose-v1"),
            {
                "delivery_request_id": parcel3.pk,
                "journey_id": journey.pk,
                "start_leg_id": leg.pk,
                "end_leg_id": leg.pk,
            },
            format="json",
        )
        assert propose_resp.status_code in (400, 403, 409)
        assert not Match.objects.filter(parcel=parcel3, journey=journey).exists()

    def test_discovery_matching_and_alerts_exclude_leaving_members_immediately(self):
        journey, leg, parcel = self._ready_trip_and_parcel()
        profile = PublicProfile.objects.create(user=self.traveler)
        store = StoreRecorder()
        with store.patch():
            api(self.traveler).put(
                reverse("me-photo"),
                {"photo": upload(png(), content_type="image/png", name="me.png")},
                format="multipart",
            )
            # Set deletion_confirmed_at directly (before cancellations or _hide_member).
            User.objects.filter(pk=self.traveler.pk).update(deletion_confirmed_at=timezone.now())
            self.traveler.refresh_from_db()
            profile.refresh_from_db()

            assert not listings.listable_journeys(at=self.now, sea_legs_enabled=False).filter(
                pk=journey.pk
            ).exists()
            assert not profiles.is_visible(profile, profiles_enabled=True)
            assert not profiles.visible_profiles().filter(pk=profile.pk).exists()
            assert photos.public_photo(self.traveler) is None
            policy = phase2_policy()
            assert not any(
                c.journey.pk == journey.pk
                for c in compatible_journeys_for_request(
                    delivery_request=parcel, policy=policy, at=self.now
                )
            )

            # Route alert fanout skips leaving subscribers.
            RouteAlert.objects.create(
                user=self.traveler,
                watches=RouteAlert.Watches.REQUESTS,
                origin_locality=self.algiers,
                destination_locality=self.setif,
            )
            before_notifs = Notification.objects.filter(recipient=self.traveler).count()
            handle_route_alert_fanout({"request_id": parcel.pk})
            assert Notification.objects.filter(recipient=self.traveler).count() == before_notifs

        # Sender leaving excludes their parcel from public listings and traveler discovery.
        User.objects.filter(pk=self.traveler.pk).update(deletion_confirmed_at=None)
        User.objects.filter(pk=self.sender.pk).update(deletion_confirmed_at=timezone.now())
        assert not listings.listable_requests(at=self.now).filter(pk=parcel.pk).exists()
        assert not any(
            c.delivery_request.pk == parcel.pk
            for c in compatible_requests_for_journey(
                journey=journey, policy=phase2_policy(), at=self.now
            )
        )

    def test_direct_service_calls_refuse_leaving_caller_and_counterparty(self):
        _enable_mock()
        depart = self.now + timedelta(hours=6)
        draft_trip = self.post_trip(
            [self.leg_payload(DRIVE, self.algiers, self.setif, depart, hours=3)]
        )
        journey, leg, parcel = self._ready_trip_and_parcel()
        offer_data = self.propose(parcel, journey, leg, leg)
        offer = Offer.objects.get(pk=offer_data["id"])
        unpaid = self.post_parcel(
            self.algiers,
            self.setif,
            ready_from=depart - timedelta(hours=2),
            ready_until=depart + timedelta(minutes=30),
            deliver_by=depart + timedelta(hours=12),
        )
        unpaid_order = PaymentOrder.objects.get(
            delivery_request=unpaid, purpose=PaymentOrder.Purpose.POSTING_DEPOSIT
        )
        guest_link = create_guest_link(
            order_id=unpaid_order.pk, actor_id=self.sender.pk, label="Aunt"
        ).link

        # Mark traveler leaving (keep rows untouched so we exercise service guards directly).
        User.objects.filter(pk=self.traveler.pk).update(deletion_confirmed_at=timezone.now())
        self.traveler.refresh_from_db()

        with self.assertRaises(PermissionDenied):
            publish_journey(journey=draft_trip, actor=self.traveler)
        with self.assertRaises((PermissionDenied, interest.IncompatibleInterest)):
            interest.register_interest(
                traveler=self.traveler, request_id=parcel.pk, journey_id=journey.pk
            )
        with self.assertRaises(v1_services.IncompatibleCandidate):
            v1_services.accept_offer(pending_offer=offer, actor=self.traveler)

        # Mark sender leaving too.
        User.objects.filter(pk=self.sender.pk).update(deletion_confirmed_at=timezone.now())
        self.sender.refresh_from_db()

        with self.assertRaises(PermissionDenied):
            create_guest_link(order_id=unpaid_order.pk, actor_id=self.sender.pk, label="New")
        with self.assertRaises(PermissionDenied):
            start_checkout(
                order_id=unpaid_order.pk,
                provider="stripe",
                actor_id=self.sender.pk,
            )
        with self.assertRaises(GuestLinkInvalid):
            start_checkout(
                order_id=unpaid_order.pk,
                provider="stripe",
                actor_id=None,
                guest_link=guest_link,
                guest_email="aunt@example.com",
            )
        assert not photos._may_upload(self.sender)

        # Counterparty leaving on create_sender_offer.
        User.objects.filter(pk=self.sender.pk).update(deletion_confirmed_at=None)
        self.sender.refresh_from_db()
        other_parcel = self.post_parcel(
            self.algiers,
            self.setif,
            ready_from=depart - timedelta(hours=2),
            ready_until=depart + timedelta(minutes=30),
            deliver_by=depart + timedelta(hours=12),
        )
        self.pay_deposit(other_parcel)
        with self.assertRaises(v1_services.IncompatibleCandidate):
            v1_services.create_sender_offer(
                sender=self.sender,
                delivery_request=other_parcel,
                journey=journey,
                start_leg_id=leg.pk,
                end_leg_id=leg.pk,
            )

    def test_stale_access_token_and_second_device_are_restricted_immediately_and_revoked_on_erase(self):
        device1 = signed_in(self.sender)
        device2 = signed_in(self.sender)
        hold = RetentionHold.objects.create(user=self.sender, reference="HOLD-DEV")

        # Device 1 confirms deletion.
        confirm_resp = APIClient().post(
            reverse("me-deletion"),
            {"password": PASSWORD, "finish_open": True},
            format="json",
            HTTP_AUTHORIZATION=f"Bearer {device1['access']}",
        )
        assert confirm_resp.status_code == 202

        # Device 2's already-issued access token is restricted immediately on writes, still reads.
        d2_read = APIClient().get(
            reverse("me"), HTTP_AUTHORIZATION=f"Bearer {device2['access']}"
        )
        assert d2_read.status_code == 200
        assert d2_read.data["deletion_confirmed_at"] is not None

        d2_write = APIClient().patch(
            reverse("me"),
            {"wilaya": "16"},
            format="json",
            HTTP_AUTHORIZATION=f"Bearer {device2['access']}",
        )
        assert d2_write.status_code == 403
        assert d2_write.data["code"] == ACCOUNT_DELETION_RESTRICTED

        # Lift hold and erase -> both devices' access and refresh tokens stop working (401).
        RetentionHold.objects.filter(pk=hold.pk).update(released_at=timezone.now())
        assert sweep_leaving_accounts() == 1
        for tokens in (device1, device2):
            assert (
                APIClient()
                .get(reverse("me"), HTTP_AUTHORIZATION=f"Bearer {tokens['access']}")
                .status_code
                == 401
            )
            assert (
                APIClient()
                .post(reverse("auth-refresh"), {"refresh": tokens["refresh"]}, format="json")
                .status_code
                == 401
            )
