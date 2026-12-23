"""Staff release a hold from the Stripe payout page by the same rule as the manual one.

The payout page offers "Release this hold" for exactly the holds `clear_hold`
accepts: a closed card chargeback's hold on a case that is not the staff
member's own, or a hold the staff member opened themselves ("Hold for Finance
review" included). A hold Wassla opened itself has no opener, so no one releases
it from the console. Every release needs a reason, and none moves money.
"""

import pytest
from django.core.exceptions import PermissionDenied
from django.test import Client, override_settings
from django.urls import reverse

from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.staff_actions import set_account_ban
from apps.admin_panel.tests.two_step_helpers import staff_login
from apps.discovery.tests.support import STATIC_STORES
from apps.finance.models import FinanceHold, PaymentAttempt, Payout
from apps.finance.payout_domain import active_holds, clear_hold, open_hold
from apps.finance.payout_execution import PayoutBlocked, assert_release_gate, open_execution_hold
from .factories import deliver_stripe_dispute
from .payout_execution_harness import H3_SETTINGS, authorise_auto_stripe, build_stripe_payout
from .test_phase8fh41_console import console_staticfiles  # noqa: F401
from .test_phase8fh4_manual import build_manual, configured_h4  # noqa: F401

pytestmark = pytest.mark.django_db

REASON = "Checked with Stripe; nothing stops this payout now."


@pytest.fixture
def world():
    with override_settings(**H3_SETTINGS, STORAGES=STATIC_STORES):
        authorise_auto_stripe(True)
        yield build_stripe_payout()


def url(payout):
    return reverse("admin_console:payout-detail", args=(payout.pk,))


def offered(hold):
    return f'name="hold_id" value="{hold.pk}"'


def signed_in(user):
    client = Client()
    staff_login(client, user)
    return client


def release(client, payout, hold, reason=REASON, **kwargs):
    return client.post(
        url(payout),
        {"action": "clear_hold", "hold_id": hold.pk, "generation": hold.generation, "reason": reason},
        **kwargs,
    )


def money(payout):
    """Everything a release must leave alone."""

    payout.refresh_from_db()
    return (
        payout.status,
        payout.amount_eur_cents,
        payout.payout_amount_minor,
        list(payout.attempts.values_list("pk", "status")),
        list(payout.funding_allocations.values_list("pk", "amount_eur_cents", "release")),
    )


def assert_released(payout, hold, actor):
    hold.refresh_from_db()
    assert hold.cleared_at and hold.cleared_by_id == actor.pk and hold.generation == 2
    assert not active_holds(payout).filter(pk=hold.pk).exists()
    log = AdminAuditLog.objects.get(action="payout.hold_cleared")
    assert (log.actor_id, log.target_id, log.reason) == (actor.pk, str(hold.pk), REASON)
    assert log.before == {"cleared_at": None, "generation": 1}
    assert log.after["generation"] == 2 and log.after["cleared_at"]


def test_a_closed_chargeback_hold_is_released_from_the_stripe_payout_page(world):
    scenario, payout, _, capture = world
    PaymentAttempt.objects.filter(pk=capture.pk).update(provider_charge_id="ch_a9")
    capture.refresh_from_db()
    deliver_stripe_dispute(Client(), capture, "dp_a9", "needs_response", "charge.dispute.created")
    hold = FinanceHold.objects.get(kind="provider_dispute")
    admin = signed_in(scenario.admin)
    before = money(payout)

    # Open: not offered, and refused if posted anyway.
    page = admin.get(url(payout)).content.decode()
    assert "charge_dispute_open" in page and offered(hold) not in page
    refused = release(admin, payout, hold, follow=True)
    assert "Payout recovery could not be completed" in refused.content.decode()
    assert active_holds(payout).filter(pk=hold.pk).exists()

    deliver_stripe_dispute(Client(), capture, "dp_a9", "lost", "charge.dispute.closed")
    page = admin.get(url(payout)).content.decode()
    assert offered(hold) in page and 'name="reason" required' in page

    # Their own case: not offered, and refused.
    assign_admin_roles(scenario.sender, ["finance"])
    own = signed_in(scenario.sender)
    assert offered(hold) not in own.get(url(payout)).content.decode()
    assert release(own, payout, hold).status_code == 302
    # Without the payout capabilities the page itself is refused.
    assign_admin_roles(scenario.outsider, ["support"])
    assert release(signed_in(scenario.outsider), payout, hold).status_code == 403
    # A reason is required.
    for reason in ("", "   ", "x" * 501):
        assert release(admin, payout, hold, reason=reason).status_code == 302
    assert active_holds(payout).filter(pk=hold.pk).exists()
    assert not AdminAuditLog.objects.filter(action="payout.hold_cleared").exists()

    released = release(admin, payout, hold)
    assert released.status_code == 302 and released.url == url(payout)
    assert_released(payout, hold, scenario.admin)
    assert payout.events.filter(reason_code="hold_cleared", actor=scenario.admin).exists()
    assert money(payout) == before


def test_the_flagging_staff_member_releases_their_finance_review_hold(world):
    scenario, payout, _, _ = world
    admin = signed_in(scenario.admin)
    before = money(payout)
    flagged = admin.post(url(payout), {"action": "flag", "reason": "operation_under_review"})
    assert flagged.status_code == 302
    hold = FinanceHold.objects.get(payout=payout, kind="compliance", cleared_at__isnull=True)
    assert hold.opened_by_id == scenario.admin.pk
    assert offered(hold) in admin.get(url(payout)).content.decode()

    # Another Finance member sees no release and is refused.
    assign_admin_roles(scenario.outsider, ["finance"])
    colleague = signed_in(scenario.outsider)
    assert offered(hold) not in colleague.get(url(payout)).content.decode()
    release(colleague, payout, hold)
    with pytest.raises(PermissionDenied, match="owning operator"):
        clear_hold(
            actor=scenario.outsider,
            payout_id=payout.pk,
            hold_id=hold.pk,
            expected_generation=hold.generation,
            reason=REASON,
        )
    release(admin, payout, hold, reason=" ")
    assert active_holds(payout).filter(pk=hold.pk).exists()
    assert not AdminAuditLog.objects.filter(action="payout.hold_cleared").exists()

    assert release(admin, payout, hold).status_code == 302
    assert_released(payout, hold, scenario.admin)
    assert money(payout) == before


def test_a_hold_wassla_opened_itself_is_released_by_no_one(world):
    scenario, payout, _, _ = world
    hold = open_execution_hold(payout, reason="transfer_binding_mismatch")
    assert hold.opened_by_id is None
    before = money(payout)
    assign_admin_roles(scenario.outsider, ["super_admin"], elevate_super_admin=True)
    for staff in (scenario.admin, scenario.outsider):
        client = signed_in(staff)
        assert offered(hold) not in client.get(url(payout)).content.decode()
        release(client, payout, hold)
        with pytest.raises(PermissionDenied, match="owning operator"):
            clear_hold(
                actor=staff,
                payout_id=payout.pk,
                hold_id=hold.pk,
                expected_generation=hold.generation,
                reason=REASON,
            )
    assert active_holds(payout).filter(pk=hold.pk).exists()
    assert not AdminAuditLog.objects.filter(action="payout.hold_cleared").exists()
    assert money(payout) == before


def test_the_manual_page_needs_a_reason_for_an_operator_hold_too(configured_h4):  # noqa: F811
    s, payout, _ = build_manual(prefix="a9-manual")
    hold = open_hold(
        actor=s.admin,
        payout_id=payout.pk,
        kind="manual",
        reason_code="manual_transfer_review",
        source_reference=f"manual:{payout.pk}:{payout.state_version}",
    )
    client = signed_in(s.admin)
    page = client.get(url(payout)).content.decode()
    assert offered(hold) in page and 'name="reason" required' in page
    before = money(payout)

    refused = release(client, payout, hold, reason="  ", follow=True)
    assert "Enter the reason for releasing this hold." in refused.content.decode()
    assert active_holds(payout).filter(pk=hold.pk).exists()

    assert release(client, payout, hold).status_code == 302
    assert_released(payout, hold, s.admin)
    assert money(payout) == before


def test_staff_never_open_or_release_a_hold_on_their_own_case(world):
    scenario, payout, _, _ = world
    assign_admin_roles(scenario.sender, ["finance"])
    own = signed_in(scenario.sender)
    before = money(payout)

    # Flagging their own payout is refused, on the page and directly.
    own.post(url(payout), {"action": "flag", "reason": "operation_under_review"})
    assert not FinanceHold.objects.filter(payout=payout, kind="compliance").exists()
    with pytest.raises(PermissionDenied, match="your own account"):
        open_hold(
            actor=scenario.sender,
            payout_id=payout.pk,
            kind="manual",
            reason_code="manual_transfer_review",
            source_reference=f"manual:{payout.pk}:{payout.state_version}",
        )

    # A hold they opened before the case became theirs is not theirs to release.
    hold = open_execution_hold(payout, reason="operation_under_review", kind="compliance", opened_by=scenario.sender)
    assert offered(hold) not in own.get(url(payout)).content.decode()
    release(own, payout, hold)
    with pytest.raises(PermissionDenied, match="your own account"):
        clear_hold(
            actor=scenario.sender,
            payout_id=payout.pk,
            hold_id=hold.pk,
            expected_generation=hold.generation,
            reason=REASON,
        )
    assert active_holds(payout).filter(pk=hold.pk).exists()
    assert not AdminAuditLog.objects.filter(
        action__in=("payout.hold_cleared", "payout.hold_opened", "payout.operation_flagged")
    ).exists()
    assert money(payout) == before


def ban(world, *, banned, reason="Offered fake identity documents."):
    scenario, payout, _, _ = world
    assign_admin_roles(scenario.outsider, ["super_admin"])
    return set_account_ban(
        actor=scenario.outsider, user_id=payout.traveler_id, banned=banned, reason=reason
    )


def test_a_ban_holds_the_payout_until_finance_releases_it(world):
    scenario, payout, _, _ = world
    ban(world, banned=True)
    hold = active_holds(payout).get()
    assert (hold.kind, hold.reason_code) == ("fraud", "account_banned")
    assert AdminAuditLog.objects.get(action="account.banned").after["payouts_held"] == 1
    with pytest.raises(PayoutBlocked, match="hold is active"):
        assert_release_gate(payout)

    # Finance decides, whoever banned the account.
    client = signed_in(scenario.admin)
    page = client.get(url(payout)).content.decode()
    assert "account is banned" in page and offered(hold) in page
    assert release(client, payout, hold).status_code == 302
    assert not active_holds(payout).exists()
    assert_release_gate(payout)
    assert AdminAuditLog.objects.get(action="payout.hold_cleared").reason == REASON


def test_a_restore_releases_only_what_the_ban_still_holds(world):
    payout = world[1]
    ban(world, banned=True)
    review = open_execution_hold(payout, reason="operation_under_review", kind="compliance")
    ban(world, banned=False, reason="The documents were genuine.")
    assert list(active_holds(payout)) == [review]
    assert AdminAuditLog.objects.get(action="account.restored").after["payouts_released"] == 1


def test_a_ban_leaves_a_finished_payout_alone(world):
    Payout.objects.filter(pk=world[1].pk).update(status="cancelled")
    ban(world, banned=True)
    assert not FinanceHold.objects.exists()
