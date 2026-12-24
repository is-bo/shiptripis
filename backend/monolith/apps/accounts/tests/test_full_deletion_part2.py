"""Full account deletion part 2: retained Finance name, deleting banned accounts & 3-year email block, 25-day follow-up."""

from __future__ import annotations

import base64
import csv
import io
import json
from datetime import datetime, timedelta
from datetime import timezone as dt_timezone
from unittest.mock import patch

import pytest
from django.core.cache import cache
from django.core.exceptions import PermissionDenied, ValidationError
from django.test import Client, TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.deletion import (
    BANNED_EMAIL_BLOCK_DURATION,
    DELETION_FOLLOWUP_NOTICE,
    delete_account,
    is_banned_email,
    reveal_retained_name,
    sweep_leaving_accounts,
)
from apps.accounts.models import AccountDeletionRequest, OAuthIdentity, User
from apps.accounts.tests.apple_support import BUNDLE_ID, serve_keys
from apps.accounts.tests.test_full_deletion_lifecycle import _bank_transfer
from apps.accounts.tests.test_social_sign_in import apple_sign_in, google_sign_in
from apps.admin_helper.tests.test_l15_keys import PAGES
from apps.admin_helper.tests.world import bearer, make_staff, new_key
from apps.admin_panel import exports, staff_actions, worklist
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import AdminRole
from apps.admin_panel.services import create_admin_invitation
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.core.retention import purge_expired_access
from apps.core.tests.l10_world import DRIVE, AcceptanceWorld, api
from apps.deals.models import Deal
from apps.finance.models import PaymentAttempt, PaymentOrder, PaymentRefund, Payout
from apps.finance.sensitive_data import decrypt
from apps.finance.tests.factories import build_scenario, request_like
from apps.matching.models import Match, Offer
from apps.notifications.models import OutboundMessage
from apps.parcels.models import ParcelRequest
from apps.trips.models import Journey, JourneyLeg

pytestmark = pytest.mark.usefixtures("simulated_stripe")

PASSWORD = "Correct-horse-42"
REASON = "Member requested deletion by email on 20 December."

PAYOUT_KEYS = {
    "PAYOUT_DATA_KEYRING": json.dumps({"k1": base64.b64encode(b"e" * 32).decode()}),
    "PAYOUT_DATA_ACTIVE_KEY_ID": "k1",
    "PAYOUT_ACCOUNT_FINGERPRINT_KEY": base64.b64encode(b"f" * 32).decode(),
}
WRONG_PAYOUT_KEYS = {
    "PAYOUT_DATA_KEYRING": json.dumps({"k1": base64.b64encode(b"z" * 32).decode()}),
    "PAYOUT_DATA_ACTIVE_KEY_ID": "k1",
    "PAYOUT_ACCOUNT_FINGERPRINT_KEY": base64.b64encode(b"y" * 32).decode(),
}


def _member(email: str, *, full_name: str = "Salim Accounting", **extra) -> User:
    extra.setdefault("is_email_verified", True)
    return User.objects.create_user(
        username=email,
        email=email,
        password=PASSWORD,
        full_name=full_name,
        **extra,
    )


def _close_scenario(world, deal):
    Deal.objects.filter(pk=deal.pk).update(status=Deal.Status.COMPLETED)
    ParcelRequest.objects.filter(pk=deal.delivery_request_id).update(
        status=ParcelRequest.Status.COMPLETED
    )
    JourneyLeg.objects.filter(journey=deal.journey).update(
        depart_at=timezone.now() - timedelta(days=2), arrive_at=None
    )


PAGES_AND_KEYS = {**PAGES, **PAYOUT_KEYS}


@override_settings(**PAGES_AND_KEYS)
class RetainedNameTests(TestCase):
    """Retained full name for Finance only on deleted accounts that paid or were paid."""

    def setUp(self):
        cache.clear()
        self.finance = make_staff("fin-rn@example.test", AdminRole.FINANCE)
        self.super_admin = make_staff("super-rn@example.test", AdminRole.SUPER_ADMIN)
        self.support = make_staff("sup-rn@example.test", AdminRole.SUPPORT)
        self.ops = make_staff("ops-rn@example.test", AdminRole.OPS)
        self.trust = make_staff("trust-rn@example.test", AdminRole.TRUST)

    def _delete_user(self, user: User) -> AccountDeletionRequest:
        user.set_password(PASSWORD)
        user.save(update_fields=("password",))
        assert delete_account(user, password=PASSWORD) is True
        user.refresh_from_db()
        assert user.deleted_at is not None
        assert user.full_name == ""
        return AccountDeletionRequest.objects.get(
            user=user, status=AccountDeletionRequest.Status.COMPLETED
        )

    def test_paid_sender_seals_name_unreadable_without_key_and_visible_only_to_finance(self):
        world = build_scenario(prefix="rn-sender")
        deal = world.accept()
        _close_scenario(world, deal)
        Payout.objects.filter(deal=deal).update(status=Payout.Status.CANCELLED)
        User.objects.filter(pk=world.sender.pk).update(full_name="Karim Paid Sender")
        world.sender.refresh_from_db()

        req = self._delete_user(world.sender)

        assert req.retained_name_sealed != ""
        assert "Karim Paid Sender" not in req.retained_name_sealed
        assert (
            decrypt(
                req.retained_name_sealed,
                model="AccountDeletionRequest",
                record=req.reference,
                field="retained_name",
            )
            == "Karim Paid Sender"
        )
        # Wrong key or wrong AAD reference cannot decrypt.
        with override_settings(**WRONG_PAYOUT_KEYS):
            with self.assertRaises(ValidationError):
                decrypt(
                    req.retained_name_sealed,
                    model="AccountDeletionRequest",
                    record=req.reference,
                    field="retained_name",
                )
        with self.assertRaises(ValidationError):
            decrypt(
                req.retained_name_sealed,
                model="AccountDeletionRequest",
                record="DEL-WRONGREF",
                field="retained_name",
            )

        payments_url = reverse("admin_console:user-detail", args=(world.sender.pk,)) + "?tab=payments"
        reveal_url = reverse("admin_console:user-retained-name", args=(world.sender.pk,))

        # Finance sees the reveal form, reveals with audited reason, and audit row holds no name.
        fin_client = Client()
        staff_login(fin_client, self.finance)
        before_html = fin_client.get(payments_url).content.decode()
        assert "Name kept for the accounts" in before_html
        assert "Karim Paid Sender" not in before_html
        assert fin_client.get(reveal_url).status_code == 405

        revealed_resp = fin_client.post(reveal_url, {"reason": "Annual accounting audit"})
        assert revealed_resp.status_code == 200
        revealed_html = revealed_resp.content.decode()
        assert "Karim Paid Sender" in revealed_html
        audit = AdminAuditLog.objects.get(action="account.retained_name_revealed")
        assert audit.actor_id == self.finance.pk
        assert audit.target_id == str(world.sender.pk)
        assert audit.reference == req.reference
        assert audit.reason == "Annual accounting audit"
        assert "karim" not in f"{audit.before}{audit.after}{audit.metadata}{audit.reason}".casefold()

        # Blank reason, oversized reason, and own-subject reveal are refused.
        for bad_reason in ("", "   ", "x" * 501):
            with self.assertRaises(ValidationError):
                reveal_retained_name(
                    actor=self.finance, user_id=world.sender.pk, reason=bad_reason
                )
        with self.assertRaises(PermissionDenied):
            reveal_retained_name(
                actor=self.finance, user_id=self.finance.pk, reason="Self"
            )

        # Staff without view_payout_sensitive see nothing and POST is 403.
        for staff in (self.support, self.ops, self.trust):
            client = Client()
            staff_login(client, staff)
            page = client.get(payments_url)
            if page.status_code == 200:
                html = page.content.decode()
                assert "Name kept for the accounts" not in html
                assert "Karim Paid Sender" not in html
            assert client.post(reveal_url, {"reason": "Peek"}).status_code == 403
            with self.assertRaises(PermissionDenied):
                reveal_retained_name(actor=staff, user_id=world.sender.pk, reason="Peek")

        # Absent from People list, People search, exports, member APIs, and AI helper.
        sup_client = Client()
        staff_login(sup_client, self.super_admin)
        people_html = sup_client.get(reverse("admin_console:users")).content.decode()
        assert "Karim Paid Sender" not in people_html
        search_html = sup_client.get(
            reverse("admin_console:users"), {"q": "Karim"}
        ).content.decode()
        assert "Karim Paid Sender" not in search_html

        today = timezone.now().astimezone(dt_timezone.utc).date()
        for kind in ("transactions", "commissions", "payouts"):
            export_req = exports.ExportRequest(
                kind=kind,
                mode="test",
                start=today - timedelta(days=2),
                end=today,
                as_of=timezone.now(),
            )
            csv_text = "".join(exports.csv_chunks(export_req))
            assert "Karim Paid Sender" not in csv_text, kind
            # Sanity-check CSV parses cleanly.
            list(csv.DictReader(io.StringIO(csv_text[1:], newline="")))

        helper_resp = Client().get(
            f"/api/admin/helper/v1/records/person/{world.sender.pk}",
            **bearer(new_key(self.super_admin)),
        )
        assert helper_resp.status_code == 200
        assert "Karim Paid Sender" not in helper_resp.content.decode()
        assert "retained_name" not in helper_resp.content.decode()

        # Member APIs never expose it.
        check_resp = api(world.sender).get(reverse("me-deletion"))
        assert "Karim Paid Sender" not in str(check_resp.data)
        assert "retained_name" not in str(check_resp.data)

    def test_paid_traveler_and_refunded_sender_keep_name_while_unpaid_and_empty_stay_blank(self):
        # 1. Paid traveler (Payout status=PAID, bank transfer settled) — Finance reveals via Payments tab.
        world = build_scenario(prefix="rn-trav")
        deal = world.accept()
        _close_scenario(world, deal)
        _bank_transfer(Payout.objects.get(deal=deal), settled=True)
        User.objects.filter(pk=world.traveler.pk).update(full_name="Tariq Paid Traveler")
        world.traveler.refresh_from_db()
        req_t = self._delete_user(world.traveler)
        fin_client = Client()
        staff_login(fin_client, self.finance)
        trav_payments = reverse("admin_console:user-detail", args=(world.traveler.pk,)) + "?tab=payments"
        trav_reveal = reverse("admin_console:user-retained-name", args=(world.traveler.pk,))
        assert "Name kept for the accounts" in fin_client.get(trav_payments).content.decode()
        trav_revealed = fin_client.post(trav_reveal, {"reason": "Tax ledger"}).content.decode()
        assert "Tariq Paid Traveler" in trav_revealed
        assert req_t.retained_name_sealed != ""

        # 2. Traveler with ONLY a CANCELLED payout -> NOT paid -> blank.
        world_c = build_scenario(prefix="rn-trav-cancel")
        deal_c = world_c.accept()
        _close_scenario(world_c, deal_c)
        Payout.objects.filter(deal=deal_c).update(status=Payout.Status.CANCELLED)
        User.objects.filter(pk=world_c.traveler.pk).update(full_name="Cancelled Only")
        world_c.traveler.refresh_from_db()
        req_tc = self._delete_user(world_c.traveler)
        assert req_tc.retained_name_sealed == ""

        # 3. Refunded sender (even if attempt status isn't SUCCEEDED, PaymentRefund counts).
        world_r = build_scenario(prefix="rn-refund")
        deal_r = world_r.accept()
        _close_scenario(world_r, deal_r)
        attempt_r = PaymentAttempt.objects.filter(
            order__owner=world_r.sender, status=PaymentAttempt.Status.SUCCEEDED
        ).first()
        assert attempt_r is not None
        order_r = attempt_r.order
        PaymentRefund.objects.create(
            order=order_r,
            attempt=attempt_r,
            amount_eur_cents=100,
            provider_amount_minor=100,
            provider="stripe",
            reason=PaymentRefund.Reason.SENDER_CANCELLED,
            status=PaymentRefund.Status.SUCCEEDED,
            succeeded_at=timezone.now(),
            idempotency_key="rn-ref-1",
        )
        PaymentAttempt.objects.filter(order=order_r).update(status=PaymentAttempt.Status.FAILED)
        User.objects.filter(pk=world_r.sender.pk).update(full_name="Rania Refunded")
        world_r.sender.refresh_from_db()
        req_r = self._delete_user(world_r.sender)
        assert (
            decrypt(
                req_r.retained_name_sealed,
                model="AccountDeletionRequest",
                record=req_r.reference,
                field="retained_name",
            )
            == "Rania Refunded"
        )

        # 4. Never paid (unpaid PaymentOrder only) -> blank, and Finance sees no panel.
        unpaid = _member("never-paid@example.com", full_name="Nabil Unpaid")
        unpaid_parcel = request_like(
            world.delivery_request, sender=unpaid, status=ParcelRequest.Status.CANCELLED
        )
        PaymentOrder.objects.create(
            owner=unpaid,
            delivery_request=unpaid_parcel,
            purpose=PaymentOrder.Purpose.POSTING_DEPOSIT,
            amount_eur_cents=2500,
            status=PaymentOrder.Status.CANCELLED,
        )
        req_u = self._delete_user(unpaid)
        assert req_u.retained_name_sealed == ""
        fin_client = Client()
        staff_login(fin_client, self.finance)
        unpaid_page = fin_client.get(
            reverse("admin_console:user-detail", args=(unpaid.pk,)) + "?tab=payments"
        ).content.decode()
        assert "Name kept for the accounts" not in unpaid_page

        # 5. Paid member with empty name -> blank.
        world_e = build_scenario(prefix="rn-empty")
        deal_e = world_e.accept()
        _close_scenario(world_e, deal_e)
        Payout.objects.filter(deal=deal_e).update(status=Payout.Status.CANCELLED)
        User.objects.filter(pk=world_e.sender.pk).update(full_name="   ")
        world_e.sender.refresh_from_db()
        req_e = self._delete_user(world_e.sender)
        assert req_e.retained_name_sealed == ""


@override_settings(**PAGES_AND_KEYS, APPLE_SIGN_IN_CLIENT_IDS=[BUNDLE_ID])
class BannedAccountDeletionTests(AcceptanceWorld, TestCase):
    """Staff deleting banned accounts, 3-year email block, expiry, and member self-delete refusal."""

    def setUp(self):
        cache.clear()
        self.build_acceptance_world()
        self.owner = make_staff("ban-del-owner@example.test", AdminRole.SUPER_ADMIN)
        self.enterContext(serve_keys())

    def test_staff_deletes_banned_account_immediately_and_blocks_email_for_3_years(self):
        banned = _member("Banned.Person@Example.com", is_banned=True, is_active=False)
        client = Client()
        staff_login(client, self.owner)
        url = reverse("admin_console:user-delete", args=(banned.pk,))

        # Staff page states the 3-year block in one sentence.
        page = client.get(url).content.decode()
        assert "The address stays blocked for 3 years." in page

        # Member's own path is STILL refused when banned.
        self_resp = api(banned).post(
            reverse("me-deletion"),
            {"password": PASSWORD, "finish_open": True},
            format="json",
        )
        assert self_resp.status_code == 403
        assert self_resp.data["code"] == "account_disabled"

        # Staff deletes -> erased, is_banned stays True, hash stored.
        posted = client.post(
            url,
            {"email": "banned.person@example.com", "reason": REASON},
            follow=True,
        )
        assert "The account is deleted." in posted.content.decode()
        banned.refresh_from_db()
        assert banned.deleted_at is not None
        assert banned.is_banned is True
        assert not banned.is_active
        req = AccountDeletionRequest.objects.get(user=banned)
        assert req.status == AccountDeletionRequest.Status.COMPLETED
        assert req.banned_email_hash != ""
        assert "banned.person" not in req.banned_email_hash.lower()

        # Re-registration refused with different case / surrounding spaces.
        variant = "  BANNED.PERSON@example.COM  "
        signup = APIClient().post(
            reverse("auth-sign-up"),
            {
                "email": variant,
                "password": "Another-strong-pass-7",
                "full_name": "Try Again",
                "phone": "+213555000222",
                "accept_terms": True,
            },
            format="json",
        )
        assert signup.status_code == 400
        assert signup.data["email"] == ["An account with this email already exists."]

        # Google and Apple first sign-in refused with account_disabled.
        for provider, sign_in in (("google", google_sign_in), ("apple", apple_sign_in)):
            with self.subTest(provider=provider):
                resp = sign_in(sub=f"new-{provider}-sub", email=variant)
                assert resp.status_code == 403, resp.data
                assert resp.data == {
                    "code": "account_disabled",
                    "detail": "This account is disabled.",
                }
        assert not OAuthIdentity.objects.exists()

        # Staff invitation is NOT refused for a banned deleted email.
        with override_settings(FRONTEND_BASE_URL="https://app.example.invalid"):
            inv, _token = create_admin_invitation(
                reason="Hired later",
                actor=self.owner,
                email="banned.person@example.com",
                role="support",
            )
        assert inv.email == "banned.person@example.com"

        # After 3 years: allowed EVEN BEFORE purge_expired_access runs.
        after_3y = req.completed_at + BANNED_EMAIL_BLOCK_DURATION + timedelta(seconds=1)
        assert is_banned_email(variant, now=after_3y) is False

        # Retention pass clears older hashes and keeps newer ones.
        fresh_banned = _member("fresh-banned@example.com", is_banned=True, is_active=False)
        assert (
            staff_actions.delete_account(
                actor=self.owner,
                user_id=fresh_banned.pk,
                email=fresh_banned.email,
                reason=REASON,
            )
            is None
        )
        fresh_req = AccountDeletionRequest.objects.get(user=fresh_banned)
        AccountDeletionRequest.objects.filter(pk=req.pk).update(
            completed_at=timezone.now() - BANNED_EMAIL_BLOCK_DURATION - timedelta(days=1)
        )
        purge_expired_access(now=timezone.now())
        req.refresh_from_db()
        fresh_req.refresh_from_db()
        assert req.banned_email_hash == ""
        assert fresh_req.banned_email_hash != ""

        # Now real sign-up and social sign-in succeed with that address.
        again = APIClient().post(
            reverse("auth-sign-up"),
            {
                "email": "banned.person@example.com",
                "password": "Another-strong-pass-7",
                "full_name": "Allowed After 3y",
                "phone": "+213555000223",
                "accept_terms": True,
            },
            format="json",
        )
        assert again.status_code == 201, again.data

    def test_banned_account_with_held_payout_waits_then_erased_by_sweep(self):
        world = build_scenario(prefix="ban-payout")
        deal = world.accept()
        _close_scenario(world, deal)
        payout = Payout.objects.get(deal=deal)
        Payout.objects.filter(pk=payout.pk).update(
            status=Payout.Status.BLOCKED,
            block_reason="account_banned",
        )
        staff_actions.set_account_ban(
            actor=self.owner, user_id=world.traveler.pk, banned=True, reason="Fraud"
        )
        world.traveler.refresh_from_db()
        original_email = world.traveler.email

        kept = staff_actions.delete_account(
            actor=self.owner,
            user_id=world.traveler.pk,
            email=original_email,
            reason=REASON,
        )
        assert kept == ("pending_payouts",)
        world.traveler.refresh_from_db()
        assert world.traveler.deletion_confirmed_at is not None
        assert world.traveler.deleted_at is None
        assert world.traveler.is_banned is True

        assert sweep_leaving_accounts() == 0
        _bank_transfer(payout, settled=True)
        assert sweep_leaving_accounts() == 1

        world.traveler.refresh_from_db()
        assert world.traveler.deleted_at is not None
        assert world.traveler.is_banned is True
        assert is_banned_email(original_email) is True

    def test_advance_services_work_for_a_banned_member_with_uncommitted_work(self):
        """SERVER-BRIEF-2.md §2: cancel_delivery_request, cancel_journey, decline_offer work when banned."""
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
        offer_id = self.propose(parcel, journey, leg, leg)["id"]

        # Unpaid parcel owned by traveler too so all 3 services execute for the banned traveler.
        self.sender = self.traveler
        unpaid_parcel = self.post_parcel(
            self.algiers,
            self.setif,
            ready_from=depart - timedelta(hours=2),
            ready_until=depart + timedelta(minutes=30),
            deliver_by=depart + timedelta(hours=12),
        )

        staff_actions.set_account_ban(
            actor=self.owner, user_id=self.traveler.pk, banned=True, reason="Policy"
        )
        self.traveler.refresh_from_db()

        kept = staff_actions.delete_account(
            actor=self.owner,
            user_id=self.traveler.pk,
            email=self.traveler.email,
            reason=REASON,
        )
        assert kept is None
        self.traveler.refresh_from_db()
        assert self.traveler.deleted_at is not None
        assert Offer.objects.get(pk=offer_id).status == Offer.Status.DECLINED
        assert Match.objects.get(offers__pk=offer_id).status == Match.Status.CANCELLED
        assert ParcelRequest.objects.get(pk=unpaid_parcel.pk).status == ParcelRequest.Status.CANCELLED
        assert Journey.objects.get(pk=journey.pk).status == Journey.Status.CANCELLED

    def test_non_banned_deleted_member_can_sign_up_and_social_sign_in_again(self):
        member = _member("free-again@example.com")
        assert delete_account(member, password=PASSWORD) is True
        assert is_banned_email("free-again@example.com") is False

        resp = google_sign_in(sub="fresh-google-sub", email="free-again@example.com")
        assert resp.status_code == 200, resp.data
        assert resp.data["user"]["id"] != member.pk


@override_settings(**PAGES_AND_KEYS)
class TwentyFiveDayFollowupTests(TestCase):
    """Requests open for 24, 25, 26 days: worklist severity/hint, People list badge & ordering, Person overview."""

    def setUp(self):
        cache.clear()
        self.support = make_staff("followup-support@example.test", AdminRole.SUPPORT)
        self.client = Client()
        staff_login(self.client, self.support)
        self.now = datetime(2026, 12, 24, 12, 0, tzinfo=dt_timezone.utc)

    def _open_request_aged(self, email: str, *, days: int) -> tuple[User, AccountDeletionRequest]:
        user = _member(email)
        created = self.now - timedelta(days=days)
        User.objects.filter(pk=user.pk).update(deletion_confirmed_at=created)
        req = AccountDeletionRequest.objects.create(
            user=user, blockers=["open_deliveries"]
        )
        AccountDeletionRequest.objects.filter(pk=req.pk).update(
            created_at=created, updated_at=created
        )
        req.refresh_from_db()
        return user, req

    def test_24_and_25_days_are_not_flagged_while_26_days_is_flagged_ordered_first_and_sends_no_email(
        self,
    ):
        for days in (24, 25):
            with self.subTest(days=days):
                AccountDeletionRequest.objects.all().delete()
                user, req = self._open_request_aged(f"age-{days}@example.com", days=days)
                with patch("django.utils.timezone.now", return_value=self.now):
                    item = worklist.work_item("deletion_requests", self.support, now=self.now)
                    assert item is not None
                    assert item.late is False
                    assert item.severity == worklist.TODAY
                    assert item.hint != DELETION_FOLLOWUP_NOTICE

                    listing = self.client.get(
                        reverse("admin_console:users"), {"status": "deletion"}
                    ).content.decode()
                    assert DELETION_FOLLOWUP_NOTICE not in listing

                    person = self.client.get(
                        reverse("admin_console:user-detail", args=(user.pk,))
                    )
                    assert person.context["body"]["deletion"]["overdue"] is False
                    assert DELETION_FOLLOWUP_NOTICE not in person.content.decode()

        # Now add 24, 25, and 26-day requests together: 26-day flips worklist late & appears FIRST.
        AccountDeletionRequest.objects.all().delete()
        u24, r24 = self._open_request_aged("order-24@example.com", days=24)
        u26, r26 = self._open_request_aged("order-26@example.com", days=26)
        u25, r25 = self._open_request_aged("order-25@example.com", days=25)

        with patch("django.utils.timezone.now", return_value=self.now):
            item = worklist.work_item("deletion_requests", self.support, now=self.now)
            assert item is not None
            assert item.late is True
            assert item.severity == worklist.URGENT
            assert item.hint == DELETION_FOLLOWUP_NOTICE

            resp = self.client.get(reverse("admin_console:users"), {"status": "deletion"})
            html = resp.content.decode()
            assert DELETION_FOLLOWUP_NOTICE in html
            # Oldest (26 days) must come first, then 25, then 24.
            pos_26 = html.index(r26.reference)
            pos_25 = html.index(r25.reference)
            pos_24 = html.index(r24.reference)
            assert pos_26 < pos_25 < pos_24

            person_26 = self.client.get(reverse("admin_console:user-detail", args=(u26.pk,)))
            assert person_26.context["body"]["deletion"]["overdue"] is True
            assert DELETION_FOLLOWUP_NOTICE in person_26.content.decode()
            person_24 = self.client.get(reverse("admin_console:user-detail", args=(u24.pk,)))
            assert person_24.context["body"]["deletion"]["overdue"] is False

        # No automatic email to the member on passing 25 days.
        assert not OutboundMessage.objects.exists()

    def test_person_overview_shows_words_and_tabs_for_open_problems_and_pending_payments(self):
        from apps.finance.tests.factories import pending_test_capture
        from apps.problems.models import ShipmentProblem

        world = build_scenario(prefix="console-new-blockers")
        deal = world.accept_with_balance_due()
        order = world.balance_order()
        _close_scenario(world, deal)
        Payout.objects.filter(deal=deal).update(status=Payout.Status.CANCELLED)
        ShipmentProblem.objects.create(
            deal=deal,
            reported_by=world.sender,
            reporter_role=ShipmentProblem.Role.SENDER,
            kind=ShipmentProblem.Kind.PARCEL_LOST,
            status=ShipmentProblem.Status.ESCALATED,
            escalated_at=timezone.now(),
        )
        pending_test_capture(order, provider="stripe")
        User.objects.filter(pk=world.sender.pk).update(deletion_confirmed_at=timezone.now())
        AccountDeletionRequest.objects.create(
            user=world.sender, blockers=["open_problems", "pending_payments"]
        )

        super_admin = make_staff("console-blk-super@example.test", AdminRole.SUPER_ADMIN)
        client = Client()
        staff_login(client, super_admin)
        resp = client.get(reverse("admin_console:user-detail", args=(world.sender.pk,)))
        html = resp.content.decode()
        assert "A problem report staff are handling" in html
        assert "A payment still settling or contested" in html
        urls = {row["label"]: row["url"] for row in resp.context["body"]["deletion"]["rows"]}
        assert "tab=trust" in urls["A problem report staff are handling"]
        assert "tab=payments" in urls["A payment still settling or contested"]
