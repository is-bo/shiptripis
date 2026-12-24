"""Staff delete the account of a member who asked by email (web/delete-account.html)."""

from __future__ import annotations

import threading
from unittest.mock import patch

import pytest

from django.core import mail
from django.core.cache import cache
from django.core.exceptions import PermissionDenied
from django.db import connection
from django.test import Client, TestCase, TransactionTestCase, override_settings
from django.urls import reverse
from rest_framework.test import APIClient

from apps.accounts.deletion import sweep_leaving_accounts
from apps.accounts.models import AccountDeletionRequest, OAuthIdentity, User
from apps.admin_helper.tests.test_l15_keys import PAGES
from apps.admin_helper.tests.world import build_world, make_staff
from apps.admin_panel import staff_actions
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.models import RetentionHold
from apps.deals.models import Deal
from apps.finance.models import LedgerEntry, PaymentAttempt
from apps.notifications.tests.factories import signed_in
from apps.parcels.models import ParcelRequest

pytestmark = pytest.mark.usefixtures("simulated_stripe")

REASON = "Asked by email on 20 December, confirmed on the 21st."


def make_member(email="Leaving@example.com", **fields):
    return User.objects.create_user(
        username=email, email=email, password="Correct-horse-42", full_name="Nadia Leaving", **fields
    )


def open_parcel(member):
    return ParcelRequest.objects.create(
        sender=member, kind=ParcelRequest.Kind.DELIVERY, status=ParcelRequest.Status.OPEN
    )


@override_settings(**PAGES)
class StaffDeletesAccountTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        cls.owner = make_staff("delete-owner@example.test", AdminRole.SUPER_ADMIN)

    def setUp(self):
        cache.clear()
        self.member = make_member()
        self.url = reverse("admin_console:user-delete", args=(self.member.pk,))
        self.page = reverse("admin_console:user-detail", args=(self.member.pk,))
        self.client = Client()
        staff_login(self.client, self.owner)

    def post(self, **changes):
        data = {"email": "leaving@EXAMPLE.com", "reason": REASON, **changes}
        return self.client.post(self.url, data, follow=True)

    def deleted(self):
        self.member.refresh_from_db()
        return self.member.deleted_at is not None

    def test_the_account_is_erased_signed_out_and_audited_without_its_address(self):
        tokens = signed_in(self.member)
        assert self.url in self.client.get(self.page).content.decode()
        asked = self.client.get(self.url).content.decode()
        assert "Delete the account of Nadia Leaving?" in asked and "This cannot be undone" in asked
        assert not self.deleted()

        shown = self.post().content.decode()

        assert "The account is deleted. Answer their email" in shown and "Apple" not in shown
        assert self.deleted() and not self.member.is_active
        assert (self.member.full_name, self.member.phone) == ("", "")
        assert not User.objects.filter(email__iexact="leaving@example.com").exists()
        refused = APIClient().get(reverse("me"), HTTP_AUTHORIZATION=f"Bearer {tokens['access']}")
        assert refused.status_code == 401
        entry = AdminAuditLog.objects.get(action="account.deletion_requested")
        assert (entry.actor, entry.target_id, entry.reason) == (self.owner, str(self.member.pk), REASON)
        req = AccountDeletionRequest.objects.get(user=self.member)
        assert req.status == AccountDeletionRequest.Status.COMPLETED
        assert entry.reference == req.reference
        assert entry.before == {"deletion_confirmed_at": None}
        assert entry.after["blockers"] == []
        assert entry.after["deletion_confirmed_at"] == self.member.deletion_confirmed_at.isoformat()
        kept = f"{entry.before}{entry.after}{entry.metadata}{entry.reference}{entry.reason}".casefold()
        assert "leaving@" not in kept and "nadia" not in kept
        # The address is free again, and the page no longer offers the button.
        make_member("leaving@example.com")
        assert self.url not in self.client.get(self.page).content.decode()
        assert "already deleted" in self.post().content.decode()
        assert AdminAuditLog.objects.filter(action="account.deletion_requested").count() == 1

    def test_the_address_and_the_reason_are_required(self):
        asked = self.client.get(self.url)
        assert "intent" not in asked.context["ask"]["form"].fields
        for change in ({"email": "someone.else@example.com"}, {"email": ""}, {"reason": " "}):
            response = self.post(**change)
            assert response.context["ask"]["form"].errors, change
            assert not self.deleted(), change
        assert not AdminAuditLog.objects.filter(action__startswith="account.").exists()

    def test_something_open_limits_the_account_until_the_sweep_finishes(self):
        parcel = open_parcel(self.member)
        asked = self.client.get(self.url)
        assert asked.context["ask"]["submit"] == "Delete account"
        asked_body = asked.content.decode()
        assert "Still open: an open parcel." in asked_body
        assert "limited at once" in asked_body
        assert "deletes itself when the rest is finished" in asked_body
        assert "gets an email when deletion is done" in asked_body

        posted = self.post().content.decode()
        assert "being deleted and is limited at once" in posted
        assert "deletes itself within an hour of the last one finishing" in posted

        self.member.refresh_from_db()
        assert self.member.deletion_confirmed_at is not None
        request = AccountDeletionRequest.objects.get(user=self.member)
        assert request.status == "open" and request.blockers == ["open_requests"] and not self.deleted()
        entry = AdminAuditLog.objects.get(action="account.deletion_requested")
        assert entry.reference == request.reference
        assert entry.before == {"deletion_confirmed_at": None}
        assert entry.after["blockers"] == ["open_requests"]
        # Already being deleted: a second staff attempt is refused.
        assert "already being deleted" in self.post().content.decode() and not self.deleted()
        assert AdminAuditLog.objects.filter(action="account.deletion_requested").count() == 1

        ParcelRequest.objects.filter(pk=parcel.pk).update(status=ParcelRequest.Status.CANCELLED)
        assert sweep_leaving_accounts() == 1
        request.refresh_from_db()
        assert self.deleted() and request.status == "completed"
        assert AccountDeletionRequest.objects.filter(user=self.member).count() == 1

    def test_a_preservation_order_blocks_it(self):
        RetentionHold.objects.create(user=self.member, reference="ORDER-1")
        assert "a preservation order" in self.post().content.decode() and not self.deleted()

    def test_an_apple_member_is_deleted_and_staff_are_told_what_to_say(self):
        OAuthIdentity.objects.create(user=self.member, provider="apple", subject="apple-subject")
        with (
            patch("apps.accounts.apple_revoke.exchange_authorization_code") as exchange,
            patch("apps.accounts.apple_revoke.revoke_token") as revoke,
        ):
            shown = self.post().content.decode()
        exchange.assert_not_called()
        revoke.assert_not_called()
        assert "ask them to remove Wassla in their Apple Account settings" in shown
        assert self.deleted() and not OAuthIdentity.objects.exists()

    def test_staff_and_already_leaving_accounts_are_refused(self):
        colleague = make_staff("delete-colleague@example.test", AdminRole.OPS)
        leaving = make_member("already-leaving@example.com")
        open_parcel(leaving)
        staff_actions.delete_account(
            actor=self.owner, user_id=leaving.pk, email=leaving.email, reason=REASON
        )
        leaving.refresh_from_db()
        for person, code in (
            (colleague, "account_delete_staff"),
            (self.owner, "account_delete_staff"),
            (leaving, "account_already_leaving"),
        ):
            with self.assertRaises(staff_actions.StaffActionError) as refused:
                staff_actions.delete_account(
                    actor=self.owner, user_id=person.pk, email=person.email, reason=REASON
                )
            assert refused.exception.code == code
            url = reverse("admin_console:user-delete", args=(person.pk,))
            assert self.client.get(url).context["ask"].get("form") is None
            person.refresh_from_db()
            assert person.deleted_at is None

    def test_only_a_super_admin_deletes(self):
        for role in (AdminRole.OPS, AdminRole.FINANCE, AdminRole.TRUST, AdminRole.SUPPORT):
            staff = make_staff(f"delete-{role}@example.test", role)
            client = Client()
            staff_login(client, staff)
            data = {"email": self.member.email, "reason": REASON}
            assert client.post(self.url, data).status_code == 403, role
            page = client.get(self.page)
            assert page.status_code == 403 or self.url not in page.content.decode(), role
            with self.assertRaises(PermissionDenied):
                staff_actions.delete_account(
                    actor=staff, user_id=self.member.pk, email=self.member.email, reason=REASON
                )
        assert not self.deleted()

    def test_no_email_goes_to_the_old_address(self):
        with self.captureOnCommitCallbacks(execute=True):
            self.post()
        assert self.deleted() and mail.outbox == []


@override_settings(**PAGES)
class DealPartyTests(TestCase):
    def test_a_party_with_an_open_delivery_stays_and_money_is_untouched(self):
        world = build_world(prefix="staff-delete")
        owner = make_staff("delete-deal-owner@example.test", AdminRole.SUPER_ADMIN)

        def money():
            return (
                list(Deal.objects.values_list("pk", "status")),
                list(PaymentAttempt.objects.values_list("pk", "status")),
                LedgerEntry.objects.count(),
            )

        before = money()
        blockers = staff_actions.delete_account(
            actor=owner, user_id=world.sender.pk, email=world.sender.email, reason=REASON
        )
        assert "open_deliveries" in blockers and money() == before
        world.sender.refresh_from_db()
        assert world.sender.deleted_at is None

    def test_staff_who_shared_a_delivery_cannot_decide_it(self):
        world = build_world(prefix="staff-delete-own")
        owner = make_staff("delete-party@example.test", AdminRole.SUPER_ADMIN)
        Deal.objects.filter(pk=world.deal.pk).update(traveler=owner)
        with self.assertRaises(staff_actions.StaffActionError) as refused:
            staff_actions.delete_account(
                actor=owner, user_id=world.sender.pk, email=world.sender.email, reason=REASON
            )
        assert refused.exception.code == "account_delete_own_case"


class ConcurrentDeleteTests(TransactionTestCase):
    def test_two_staff_deleting_at_once_delete_once(self):
        actors = [make_staff(f"race-{n}@example.test", AdminRole.SUPER_ADMIN) for n in range(2)]
        member = make_member()
        barrier, answers = threading.Barrier(2), []

        def run(actor):
            try:
                barrier.wait(10)
                answers.append(staff_actions.delete_account(
                    actor=actor, user_id=member.pk, email="leaving@example.com", reason=REASON
                ))
            except staff_actions.StaffActionError as exc:
                answers.append(exc.code)
            finally:
                connection.close()

        threads = [threading.Thread(target=run, args=(actor,)) for actor in actors]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join(30)
        assert None in answers
        other = [a for a in answers if a is not None]
        assert len(other) == 1 and other[0] in {"account_deleted", "account_already_leaving"}
        assert User.objects.get(pk=member.pk).deleted_at is not None
        assert AdminAuditLog.objects.filter(action="account.deletion_requested").count() == 1
