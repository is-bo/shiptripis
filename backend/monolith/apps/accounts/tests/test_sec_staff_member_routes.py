"""S1: staff powers live only in the console, never on a member route.

Four things are defended here.

**A staff bearer token opens nothing.** The member API refuses it at
authentication, whichever route it names, because a token proves a password
and staff work requires the console's second step.

**A staff account gets no extra reach on a member route.** Even a forced staff
superuser is answered exactly as an unrelated member is.

**Staff cannot sign in to the member app at all**, by password or by Google.

**Promotion ends the member sessions.** Turning a member into staff ends every
live sign-in and refuses its refresh token, and a later role edit moves
nothing again.
"""

from __future__ import annotations

from unittest.mock import patch

import pytest
from django.contrib.auth.models import Group
from django.test import TestCase
from django.urls import reverse
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import SignInSession, User
from apps.accounts.sessions import start_session
from apps.admin_panel.permissions import AdminRole, assign_admin_roles
from apps.deals.tests.phase4_factories import fund_scenario
from apps.disputes.models import Dispute, DisputeEvidence
from apps.parcels.models import ParcelMedia

pytestmark = pytest.mark.usefixtures("simulated_stripe")

PASSWORD = "Strong-pass-123!"

#: The five Phase 4 model permissions member routes no longer read.
LEGACY_PERMISSIONS = (
    ("disputes", "view_dispute"),
    ("disputes", "view_dispute_evidence"),
    ("disputes", "resolve_dispute"),
    ("deals", "record_no_show"),
    ("finance", "settle_payout"),
)


def staff_user(email: str) -> User:
    return User.objects.create_user(
        username=email,
        email=email,
        password=PASSWORD,
        full_name="Staff Member",
        is_staff=True,
    )


def member_client(user) -> APIClient:
    client = APIClient()
    client.force_authenticate(user=user)
    return client


class MemberRouteWorld(TestCase):
    """One funded Deal with a dispute, evidence, a payment order and a photo."""

    def setUp(self):
        self.scenario = fund_scenario(self.client, prefix="s1-world")
        self.deal = self.scenario.deal
        self.order = self.scenario.base.balance_order()
        self.dispute = Dispute.objects.create(
            deal=self.deal,
            opened_by=self.scenario.sender,
            opened_by_role=Dispute.OpenedByRole.SENDER,
            status=Dispute.Status.OPEN,
            category=Dispute.Category.OTHER,
            reason_text="Something went wrong.",
        )
        self.evidence = DisputeEvidence.objects.create(
            dispute=self.dispute,
            submitted_by=self.scenario.sender,
            kind=DisputeEvidence.Kind.TEXT,
            text="Evidence.",
        )
        self.media = ParcelMedia.objects.create(
            parcel=self.scenario.delivery_request,
            uploaded_by=self.scenario.sender,
            purpose=ParcelMedia.Purpose.ITEM_PHOTO,
            bucket="s1-parcel-test",
            object_key="parcels/s1/photo.jpg",
            content_type="image/jpeg",
            bytes=1024,
        )

    def routes(self) -> dict[str, tuple[str, str, dict | None]]:
        """Every member route with an object a stranger may not reach."""

        request_pk = self.scenario.delivery_request.pk
        return {
            "dispute-detail": (
                "get",
                reverse("disputes-detail", args=[self.dispute.pk]),
                None,
            ),
            "dispute-evidence": (
                "post",
                reverse("disputes-evidence", args=[self.dispute.pk]),
                {"kind": "text", "text": "Let me in."},
            ),
            "dispute-evidence-url": (
                "get",
                reverse(
                    "disputes-evidence-url",
                    args=[self.dispute.pk, self.evidence.pk],
                ),
                None,
            ),
            "deal-disputes": (
                "get",
                reverse("disputes-list", args=[self.deal.pk]),
                None,
            ),
            "payment-order": (
                "get",
                reverse("finance-order-detail", args=[self.order.public_reference]),
                None,
            ),
            "posting-deposit": (
                "get",
                reverse("finance-posting-deposit", args=[request_pk]),
                None,
            ),
            "deal-payment": (
                "get",
                reverse("finance-deal-payment", args=[self.deal.pk]),
                None,
            ),
            "parcel-media": (
                "get",
                reverse("parcels-media-url", args=[request_pk, self.media.pk]),
                None,
            ),
            "pricing": (
                "get",
                reverse("parcels-pricing", args=[request_pk]),
                None,
            ),
            "ratings": (
                "get",
                reverse("ratings-list", args=[self.deal.pk]),
                None,
            ),
            "boost": (
                "get",
                reverse("boosts-intent", args=[request_pk]),
                None,
            ),
            "deal-detail": (
                "get",
                reverse("deals-detail", args=[self.deal.pk]),
                None,
            ),
            "me": ("get", "/api/me", None),
        }

    def call(self, client, route):
        method, url, body = route
        if body is None:
            return getattr(client, method)(url)
        return getattr(client, method)(url, body, format="json")


class StaffBearerTokenTests(MemberRouteWorld):
    def test_a_staff_access_token_is_refused_on_every_member_route(self):
        staff = staff_user("s1-bearer-staff@example.com")
        client = APIClient()
        client.credentials(
            HTTP_AUTHORIZATION=f"Bearer {RefreshToken.for_user(staff).access_token}"
        )

        for name, route in self.routes().items():
            response = self.call(client, route)
            assert response.status_code == 401, (name, response.data)
            assert response.data["detail"].code == "staff_account", name

    def test_a_member_access_token_still_works(self):
        client = APIClient()
        client.credentials(
            HTTP_AUTHORIZATION=(
                f"Bearer {RefreshToken.for_user(self.scenario.sender).access_token}"
            )
        )
        assert client.get("/api/me").status_code == 200


class StaffHasNoMemberPowersTests(MemberRouteWorld):
    def test_a_forced_staff_superuser_is_answered_as_an_unrelated_member(self):
        staff = User.objects.create_superuser(
            email="s1-super@example.com",
            username="s1-super@example.com",
            password=PASSWORD,
        )
        outsider = member_client(self.scenario.outsider)
        forced = member_client(staff)

        for name, route in self.routes().items():
            assert self.call(forced, route).status_code == self.call(
                outsider, route
            ).status_code, name

    def test_a_party_still_reaches_their_own_member_data(self):
        sender = member_client(self.scenario.sender)
        for name in ("deal-detail", "deal-disputes", "deal-payment", "ratings"):
            assert self.call(sender, self.routes()[name]).status_code == 200, name


class StaffMemberSignInTests(TestCase):
    def test_a_right_staff_password_is_answered_as_a_wrong_one(self):
        # Rewritten 2026-12-23: this route is open to everyone, so its answer
        # must not confirm a staff password or that the account is staff.
        staff = staff_user("s1-sign-in@example.com")

        right, wrong = (
            APIClient().post(
                reverse("auth-sign-in"),
                {"email": staff.email, "password": password},
                format="json",
            )
            for password in (PASSWORD, "Wrong-pass-123!")
        )

        assert right.status_code == wrong.status_code == 400
        assert right.data == wrong.data
        assert not SignInSession.objects.filter(user=staff).exists()

    def test_google_sign_in_of_a_staff_account_is_refused(self):
        staff = staff_user("s1-google@example.com")
        claim = {
            "sub": "sub-staff",
            "email": staff.email,
            "email_verified": True,
            "name": "Staff Member",
        }
        with patch("apps.accounts.views.verify_id_token", return_value=claim):
            response = APIClient().post(
                reverse("auth-oauth-google"), {"id_token": "x"}, format="json"
            )

        assert response.status_code == 403, response.data
        assert response.data["code"] == "staff_account"
        assert not SignInSession.objects.filter(user=staff).exists()


class StaffPromotionTests(TestCase):
    def setUp(self):
        self.member = User.objects.create_user(
            username="s1-promoted@example.com",
            email="s1-promoted@example.com",
            password=PASSWORD,
            full_name="Promoted Member",
        )

    def test_promotion_ends_the_member_sessions_and_refuses_their_refresh(self):
        session = start_session(self.member)
        refresh = RefreshToken.for_user(self.member)
        refresh["sid"] = session.pk.hex

        assign_admin_roles(self.member, (AdminRole.SUPPORT,))

        session.refresh_from_db()
        assert session.ended_at is not None
        refused = APIClient().post(
            reverse("auth-refresh"), {"refresh": str(refresh)}, format="json"
        )
        assert refused.status_code == 401, refused.data

    def test_a_staff_account_older_member_sign_in_cannot_refresh(self):
        session = start_session(self.member)
        refresh = RefreshToken.for_user(self.member)
        refresh["sid"] = session.pk.hex
        # Made staff without its sign-ins ending, as before this rule.
        User.objects.filter(pk=self.member.pk).update(is_staff=True)

        refused = APIClient().post(
            reverse("auth-refresh"), {"refresh": str(refresh)}, format="json"
        )
        assert refused.status_code == 401, refused.data

    def test_a_later_role_edit_does_not_end_sessions_again(self):
        assign_admin_roles(self.member, (AdminRole.SUPPORT,))
        epoch = User.objects.get(pk=self.member.pk).session_epoch

        assign_admin_roles(User.objects.get(pk=self.member.pk), (AdminRole.SUPPORT,))

        assert User.objects.get(pk=self.member.pk).session_epoch == epoch


class LegacyModelGrantMigrationTests(TestCase):
    def test_no_group_holds_a_legacy_model_permission(self):
        for app_label, codename in LEGACY_PERMISSIONS:
            assert not Group.objects.filter(
                permissions__content_type__app_label=app_label,
                permissions__codename=codename,
            ).exists(), (app_label, codename)

    def test_no_user_holds_a_direct_permission(self):
        assert not User.user_permissions.through.objects.exists()


class AdminMatchesExplainTests(TestCase):
    """The explain diagnostic moved off the member API onto the console."""

    def setUp(self):
        self.owner = User.objects.create_superuser(
            email="s1-explain@example.com",
            username="s1-explain@example.com",
            password=PASSWORD,
        )

    def test_a_verified_console_session_with_view_matches_is_not_refused(self):
        from apps.admin_panel.tests.two_step_helpers import staff_login

        client = APIClient()
        staff_login(client, self.owner)
        response = client.get(
            reverse("admin-matches-explain"),
            {"parcel_id": 1, "journey_id": 1},
        )
        # The gate passed; the ids are simply not found.
        assert response.status_code != 403, response.data
        assert response.status_code == 404

    def test_a_bearer_token_alone_is_refused_by_the_second_step(self):
        staff = staff_user("s1-explain-bearer@example.com")
        response = APIClient().get(
            reverse("admin-matches-explain"),
            {"parcel_id": 1, "journey_id": 1},
            HTTP_AUTHORIZATION=f"Bearer {RefreshToken.for_user(staff).access_token}",
        )
        assert response.status_code == 403
        assert response.data["code"] == "admin_two_step_required"

    def test_the_old_member_route_is_gone(self):
        assert APIClient().get("/api/matches/explain").status_code == 404
