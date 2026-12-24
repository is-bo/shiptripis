"""A3 / full deletion: a blocked attempt records nothing until confirmed with finish_open.

Without `finish_open`, a blocked deletion returns 409 `account_deletion_blocked`
with no `request_reference` and records nothing. Confirming with `finish_open`
sets `User.deletion_confirmed_at`, keeps one open request (reference, last-seen
blockers), hides the member, and lets the account finish and complete the same
request. An immediate deletion also completes one request row.
"""

from __future__ import annotations

import pytest

from django.core.cache import cache
from django.test import Client, TestCase, override_settings
from django.urls import reverse
from rest_framework.test import APIClient

from apps.accounts.deletion import BLOCKER_REQUESTS, advance_leaving
from apps.accounts.models import (
    DELETION_REFERENCE_ALPHABET,
    AccountDeletionRequest,
    User,
)
from apps.admin_panel import worklist
from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.discovery.models import PublicProfile
from apps.discovery.tests.support import STATIC_STORES
from apps.finance.models import PaymentRefund, Payout
from apps.notifications.tests.factories import signed_in
from apps.parcels.models import ParcelRequest

pytestmark = pytest.mark.usefixtures("simulated_stripe")

DELETION = reverse("me-deletion")
PASSWORD = "Correct-horse-42"


def make_member(email="leaving@example.com"):
    return User.objects.create_user(
        username=email, email=email, password=PASSWORD, full_name="Nadia Leaving"
    )


def blocked_by_open_request(user):
    """An open parcel request is one of deletion's blockers."""

    return ParcelRequest.objects.create(
        sender=user,
        kind=ParcelRequest.Kind.DELIVERY,
        status=ParcelRequest.Status.OPEN,
    )


def delete(user, **body):
    client = APIClient()
    client.force_authenticate(user=user)
    return client.post(DELETION, body, format="json")


def check(user):
    client = APIClient()
    client.force_authenticate(user=user)
    return client.get(DELETION)


def make_staff(email, role):
    user = User.objects.create_user(
        username=email,
        email=email,
        password=PASSWORD,
        full_name="Staff Person",
        is_staff=True,
    )
    assign_admin_roles(user, [role])
    return user


class DeletionRequestTests(TestCase):
    def setUp(self):
        cache.clear()

    def test_blocked_without_finish_open_records_nothing_and_confirm_keeps_one_request(self):
        member = make_member()
        PublicProfile.objects.create(user=member)
        blocked_by_open_request(member)

        refused = delete(member, password=PASSWORD)

        assert refused.status_code == 409
        assert refused.data == {
            "code": "account_deletion_blocked",
            "blockers": [BLOCKER_REQUESTS],
        }
        assert not AccountDeletionRequest.objects.exists()
        member.refresh_from_db()
        assert member.deletion_confirmed_at is None
        assert PublicProfile.objects.filter(user=member).exists()

        first = delete(member, password=PASSWORD, finish_open=True)

        assert first.status_code == 202
        member.refresh_from_db()
        first_confirmed_at = member.deletion_confirmed_at
        assert first_confirmed_at is not None
        assert not PublicProfile.objects.filter(user=member).exists()
        row = AccountDeletionRequest.objects.get()
        assert row.status == AccountDeletionRequest.Status.OPEN
        assert row.blockers == [BLOCKER_REQUESTS]
        assert row.user_id == member.pk
        assert row.reference == first.data["request"]["reference"]
        assert len(row.reference) == len("DEL-") + 8
        assert row.reference.startswith("DEL-")
        assert set(row.reference[4:]) <= set(DELETION_REFERENCE_ALPHABET)
        assert first.data["request"]["requested_at"] == row.created_at.isoformat()
        assert first.data["blockers"] == [BLOCKER_REQUESTS]
        assert Payout.objects.count() == 0
        assert PaymentRefund.objects.count() == 0

        # A repeat confirm keeps the first timestamp and the one request, and
        # refreshes the blockers it holds.
        AccountDeletionRequest.objects.update(blockers=["stale"])
        second = delete(member, password=PASSWORD, finish_open=True)

        assert second.status_code == 202
        assert second.data["request"]["reference"] == first.data["request"]["reference"]
        assert second.data["request"]["requested_at"] == first.data["request"]["requested_at"]
        assert AccountDeletionRequest.objects.count() == 1
        member.refresh_from_db()
        assert member.deletion_confirmed_at == first_confirmed_at
        row.refresh_from_db()
        assert row.created_at.isoformat() == first.data["request"]["requested_at"]
        assert row.blockers == [BLOCKER_REQUESTS]

    def test_a_wrong_password_keeps_no_request(self):
        member = make_member()
        blocked_by_open_request(member)

        response = delete(member, password="not-it")

        assert response.status_code == 400
        assert response.data["code"] == "password_incorrect"
        assert not AccountDeletionRequest.objects.exists()

    def test_a_staff_account_keeps_no_request(self):
        staff = make_staff("staff@example.com", "support")

        response = delete(staff, password=PASSWORD)

        assert response.status_code == 403
        assert response.data["code"] == "staff_account"
        assert not AccountDeletionRequest.objects.exists()

    def test_the_check_shows_the_open_request_only_once_confirmed(self):
        member = make_member()
        blocked_by_open_request(member)
        assert delete(member, password=PASSWORD).status_code == 409
        assert check(member).data["request"] is None

        # An older open row whose member never confirmed stays hidden from the app.
        legacy = AccountDeletionRequest.objects.create(
            user=member, blockers=[BLOCKER_REQUESTS]
        )
        assert check(member).data["request"] is None

        confirmed = delete(member, password=PASSWORD, finish_open=True)
        assert confirmed.status_code == 202
        member.refresh_from_db()

        response = check(member)

        assert response.status_code == 200
        assert response.data["blockers"] == [BLOCKER_REQUESTS]
        assert response.data["request"] == {
            "reference": legacy.reference,
            "requested_at": legacy.created_at.isoformat(),
            "blockers": [BLOCKER_REQUESTS],
        }

    def test_clearing_the_blockers_deletes_and_completes_the_request(self):
        member = make_member()
        parcel = blocked_by_open_request(member)
        confirmed = delete(member, password=PASSWORD, finish_open=True)
        assert confirmed.status_code == 202
        reference = confirmed.data["request"]["reference"]

        parcel.status = ParcelRequest.Status.COMPLETED
        parcel.save(update_fields=["status"])
        assert advance_leaving(member.pk) is True

        row = AccountDeletionRequest.objects.get()
        assert row.reference == reference
        assert row.status == AccountDeletionRequest.Status.COMPLETED
        assert row.completed_at is not None
        member.refresh_from_db()
        assert not member.is_active
        assert member.deleted_at is not None

    def test_immediate_deletion_completes_one_request_row(self):
        member = make_member()

        assert delete(member, password=PASSWORD).status_code == 204
        row = AccountDeletionRequest.objects.get(user=member)
        assert row.status == AccountDeletionRequest.Status.COMPLETED
        assert row.completed_at is not None

    def test_the_old_access_token_is_refused_after_deletion(self):
        # The store test already proves the refresh token, push devices and the
        # public profile are gone after a completed deletion; only the access
        # token is added here.
        member = make_member()
        tokens = signed_in(member)

        assert delete(member, password=PASSWORD).status_code == 204
        refused = APIClient().get(
            reverse("me"), HTTP_AUTHORIZATION=f"Bearer {tokens['access']}"
        )

        assert refused.status_code == 401


@override_settings(STORAGES=STATIC_STORES)
class ConsoleDeletionRequestTests(TestCase):
    def setUp(self):
        cache.clear()

    def open_requests(self):
        people = []
        for index in range(2):
            member = make_member(f"deleting-{index}@example.com")
            blocked_by_open_request(member)
            confirmed = delete(member, password=PASSWORD, finish_open=True)
            assert confirmed.status_code == 202
            people.append((member, confirmed.data["request"]["reference"]))
        return people

    def test_the_work_list_counts_open_requests(self):
        people = self.open_requests()
        support = make_staff("worklist-support@example.com", "support")

        item = worklist.work_item("deletion_requests", support)

        assert item is not None
        assert item.count == 2
        assert item.oldest_waiting_since is not None
        assert item.url.endswith("?status=deletion")
        assert worklist.rows("deletion_requests", support).count() == 2
        bystander = make_member("bystander@example.com")
        page = Client()
        staff_login(page, support)
        listing = page.get(item.url).content.decode()
        for member, _reference in people:
            assert member.email in listing
        assert bystander.email not in listing

        ops = make_staff("worklist-ops@example.com", "ops")
        assert worklist.work_item("deletion_requests", ops) is None

    def test_the_asked_to_leave_list_says_what_still_blocks_each_request(self):
        people = self.open_requests()
        client = Client()
        staff_login(client, make_staff("leaving-support@example.com", "support"))

        response = client.get(reverse("admin_console:users"), {"status": "deletion"})

        assert len(response.context["table"]["rows"]) == 2
        counts = {tab["label"]: tab["count"] for tab in response.context["tabs"]}
        assert counts["Asked to leave"] == 2
        shown = response.content.decode()
        for _member, reference in people:
            assert reference in shown
        assert "An open parcel. As checked" in shown and "How it ends" in shown

    def test_the_person_page_shows_the_request_to_staff(self):
        member, reference = self.open_requests()[0]
        support = make_staff("person-support@example.com", "support")
        client = Client()
        staff_login(client, support)

        response = client.get(reverse("admin_console:user-detail", args=(member.pk,)))

        assert response.status_code == 200
        shown = response.context["body"]["deletion"]
        assert shown["reference"] == reference
        assert shown["open"] is True
        assert shown["being_deleted"] is True
        assert shown["confirmed_at"] is not None
        assert shown["state"] == "Being deleted"
        assert shown["blockers"] == ["open requests"]
        body = response.content.decode()
        assert reference in body
        assert "Being deleted" in body
        assert "deletes itself within an hour of the last one finishing" in body
        assert "An open parcel" in body and "Still open" in body

        # An older unconfirmed open request still reads as Open, not Being deleted.
        legacy_member = make_member("legacy-unconfirmed@example.com")
        blocked_by_open_request(legacy_member)
        legacy_req = AccountDeletionRequest.objects.create(
            user=legacy_member, blockers=[BLOCKER_REQUESTS]
        )
        legacy_resp = client.get(
            reverse("admin_console:user-detail", args=(legacy_member.pk,))
        )
        legacy_shown = legacy_resp.context["body"]["deletion"]
        assert legacy_shown["reference"] == legacy_req.reference
        assert legacy_shown["being_deleted"] is False
        assert legacy_shown["state"] == "Open"
        assert "Asked to delete the account" in legacy_resp.content.decode()

        nobody = User.objects.create_user(
            username="person-nobody@example.com",
            email="person-nobody@example.com",
            password=PASSWORD,
            full_name="No Role",
            is_staff=True,
        )
        refused = Client()
        staff_login(refused, nobody)
        assert (
            refused.get(
                reverse("admin_console:user-detail", args=(member.pk,))
            ).status_code
            == 403
        )
