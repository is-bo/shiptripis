"""Cancel an unsent manual payout from the staff console (phase 6)."""

from __future__ import annotations

from datetime import timedelta
from urllib.parse import urlencode

import pytest
from django.contrib.auth.models import Group, Permission
from django.test import Client, override_settings
from django.urls import reverse
from django.utils import timezone

from apps.admin_panel.console_presenters import format_minor_amount
from apps.admin_panel.console_two_step import KEPT_FORM_KEY
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login, verify_session
from apps.core.admin_display import format_eur
from apps.finance.models import LedgerTransaction, PayoutFundingRelease
from apps.finance.payout_domain import open_hold
from apps.finance.tests.factories import make_user
from apps.finance.tests.test_manual_cancel import REASON, _drive
from apps.finance.tests.test_manual_eur_payouts import (
    build_funded_manual_eur,
    deliver_and_release,
)
from apps.finance.tests.test_phase8fh4_manual import (  # noqa: F401
    build_manual,
    configured_h4,
)

pytestmark = pytest.mark.django_db

ATTESTATION = "I verified that no money left Wassla’s account"
REFUSED = "Cancelling the unsent payout was refused."
ALERT = "Stop any instruction at the bank first. This action cannot recall a transfer."
CONFIRM = "Confirm that no money left Wassla’s account before you cancel."
OWED = (
    "The traveler is still owed this money. Cancelling does not pay them. "
    "Paying later requires a new instruction."
)


@pytest.fixture(autouse=True)
def unhashed_static():
    with override_settings(
        STORAGES={
            "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
            "staticfiles": {
                "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
            },
        }
    ):
        yield


def _url(payout):
    return reverse("admin_console:payout-detail", args=[payout.pk])


def _ask(client, url):
    """The question before an unsent payout is cancelled: the same page, asked."""

    response = client.get(url, {"ask": "cancel"})
    assert response.status_code == 200
    return response.content.decode()


def _owed_line(payout):
    first = (payout.traveler.full_name or payout.traveler.email).split()[0]
    return (
        f"<dt>Owed to {first} (EUR)</dt>"
        f"<dd>{format_eur(payout.amount_eur_cents)}</dd>"
    )


def _payload(payout, **overrides):
    attempt = payout.attempts.order_by("-sequence").first()
    data = {
        "action": "cancel_unsent",
        "state_version": str(payout.state_version),
        "sequence": str(attempt.sequence),
        "reason": REASON,
        "unsent": "on",
    }
    data.update(overrides)
    return data


def _audits(payout):
    return AdminAuditLog.objects.filter(
        action="payout.manual_transfer_cancelled", target_id=str(payout.pk)
    ).count()


def _state(payout):
    payout.refresh_from_db()
    attempt = payout.attempts.order_by("-sequence").first()
    return {
        "status": payout.status,
        "state_version": payout.state_version,
        "attempt": attempt.status if attempt else None,
        "events": list(
            payout.events.order_by("sequence").values_list(
                "reason_code", "previous_state", "new_state"
            )
        ),
        "releases": PayoutFundingRelease.objects.filter(
            allocation__payout=payout
        ).count(),
        "audits": _audits(payout),
        "ledger": LedgerTransaction.objects.count(),
    }


def test_dzd_console_shows_the_controls_and_cancels_with_a_visible_outcome(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="console-cancel-dzd")
    payout = _drive(payout, s.admin, "processing")
    client = Client()
    staff_login(client, s.admin)
    url = _url(payout)

    page = client.get(url)
    assert page.status_code == 200
    body = page.content.decode()
    amount = format_minor_amount(payout.payout_amount_minor, 0, "DZD")
    name = payout.traveler.full_name or payout.traveler.email
    assert f'<h1>{amount} to <span dir="auto">{name}</span></h1>' in body
    assert _owed_line(payout) in body
    assert f'href="{reverse("admin_console:deal-detail", args=[payout.deal_id])}"' in body
    assert "Cancel unsent payout" in body
    assert f'href="{url}?ask=cancel"' in body
    assert "DZD DZD" not in body
    # Nothing can be cancelled from the page itself: the form is in the question.
    assert 'value="cancel_unsent"' not in body and 'name="unsent"' not in body
    asked = _ask(client, url)
    assert 'role="dialog"' in asked
    assert f"<strong>{amount}</strong>" in asked
    assert "DZD DZD" not in asked
    assert ALERT in asked
    assert CONFIRM in asked
    assert OWED in asked
    assert ATTESTATION in asked
    assert '<input type="checkbox" name="unsent" id="st-cancel-unsent" required>' in asked
    assert 'name="csrfmiddlewaretoken"' in asked
    assert 'minlength="1"' in asked and 'maxlength="500"' in asked
    assert f'name="state_version" value="{payout.state_version}"' in asked
    assert 'name="sequence" value="1"' in asked

    version = payout.state_version
    query = urlencode(
        {
            "q": "parcel 123",
            "status": "processing",
            "page": "2",
            "attention": "1",
            "unresolved": "1",
            "mode": "test",
            "next": "https://example.test/",
        }
    )
    response = client.post(f"{url}?{query}", _payload(payout), follow=True)
    assert response.redirect_chain[0][1] == 302
    assert response.redirect_chain[0][0].endswith("#st-timeline-head")
    assert "q=parcel+123" in response.redirect_chain[0][0]
    assert "status=processing" in response.redirect_chain[0][0]
    assert "page=2" in response.redirect_chain[0][0]
    assert "attention=1" in response.redirect_chain[0][0]
    assert "unresolved=1" in response.redirect_chain[0][0]
    assert "mode=test" in response.redirect_chain[0][0]
    assert "example.test" not in response.redirect_chain[0][0]
    assert response.status_code == 200

    payout.refresh_from_db()
    assert payout.status == "eligible"
    assert payout.state_version == version + 2
    assert payout.sent_at is None and payout.paid_at is None
    attempt = payout.attempts.get(sequence=1)
    assert attempt.status == "cancelled"
    assert PayoutFundingRelease.objects.filter(
        allocation__payout=payout, allocation__attempt=attempt
    ).exists()
    assert not LedgerTransaction.objects.filter(entries__payout_id=payout.pk).exists()
    audit = AdminAuditLog.objects.get(
        action="payout.manual_transfer_cancelled", target_id=str(payout.pk)
    )
    assert audit.actor_id == s.admin.pk and audit.reason == REASON
    assert audit.after["unsent"] is True and audit.after["status"] == "eligible"

    shown = response.content.decode()
    assert "Unsent payout cancelled." in shown
    assert "Transfer cancelled" in shown
    assert "Payout returned to the queue" in shown
    assert "Ready to send" in shown
    assert f'<a class="back" href="{reverse("admin_console:payouts")}' in shown
    assert "All payouts</a>" in shown
    assert "Cancel unsent payout" not in shown


def test_eur_paid_console_cancels_and_reverses_the_settlement(
    configured_h4,  # noqa: F811
):
    scenario, payout, *_ = build_funded_manual_eur("console-cancel-eur")
    payout = deliver_and_release(scenario, payout)
    payout = _drive(payout, scenario.admin, "paid")
    assert payout.payout_currency == "EUR"
    original = LedgerTransaction.objects.get(key=f"payout:{payout.pk}")
    version = payout.state_version

    client = Client()
    staff_login(client, scenario.admin)
    url = _url(payout)
    page = client.get(url)
    assert page.status_code == 200
    body = page.content.decode()
    assert "Settlement recorded" in body
    assert _owed_line(payout) in body
    total = f"<dt>Sent</dt><dd>{format_eur(payout.payout_amount_minor)}</dd>"
    assert total in body
    assert "Send exactly this amount" not in body
    assert "data-copy-label=\"destination amount\"" not in body
    assert "Cancel unsent payout" in body
    asked = _ask(client, url)
    assert f"<strong>{format_eur(payout.payout_amount_minor)} EUR</strong>" in asked
    assert ATTESTATION in asked
    assert OWED in asked
    assert "the recorded settlement is reversed in the ledger" in asked

    response = client.post(url, _payload(payout), follow=True)
    assert response.status_code == 200
    payout.refresh_from_db()
    assert payout.status == "eligible"
    assert payout.state_version == version + 2
    assert payout.paid_at is None and payout.settled_at is None
    assert payout.attempts.get(sequence=1).status == "cancelled"
    assert LedgerTransaction.objects.filter(reverses_id=original.pk).exists()

    shown = response.content.decode()
    assert "Unsent payout cancelled." in shown
    assert "Transfer cancelled" in shown
    assert "Payout returned to the queue" in shown
    assert "Cancel unsent payout" not in shown


def test_only_finance_and_super_see_the_control_and_never_on_their_own_case(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="console-cancel-role")
    payout = _drive(payout, s.admin, "processing")
    before = _state(payout)
    url = _url(payout)
    client = Client()

    support = make_user("console-cancel-support@example.test", is_staff=True)
    assign_admin_roles(support, ["support"])
    staff_login(client, support)
    assert client.get(url).status_code == 403
    assert client.post(url, _payload(payout)).status_code == 403
    assert _state(payout) == before

    super_admin = make_user("console-cancel-super@example.test", is_staff=True)
    assign_admin_roles(super_admin, ["super_admin"])
    staff_login(client, super_admin)
    assert "Cancel unsent payout" in client.get(url).content.decode()

    for party in (s.sender, s.traveler):
        assign_admin_roles(party, ["finance"])
        staff_login(client, party)
        own = client.get(url)
        assert own.status_code == 200
        assert "Cancel unsent payout" not in own.content.decode()
        refused = client.post(url, _payload(payout))
        assert refused.status_code == 200
        body = refused.content.decode()
        assert REFUSED in body and "own account" in body
        assert _state(payout) == before


def test_stale_second_step_redirects_then_resubmits_after_verifying(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="console-cancel-mfa")
    payout = _drive(payout, s.admin, "processing")
    before = _state(payout)
    url = _url(payout)
    stale = Client()
    stale.force_login(s.admin)
    verify_session(stale, s.admin, at=timezone.now() - timedelta(minutes=11))

    refused = stale.post(url, _payload(payout))
    assert refused.status_code == 302
    assert refused["Location"].startswith(reverse("admin_console:two-step-verify"))
    assert urlencode({"next": url}) in refused["Location"]
    assert _state(payout) == before

    verify_session(stale, s.admin)
    done = stale.post(url, _payload(payout), follow=True)
    assert done.status_code == 200
    payout.refresh_from_db()
    assert payout.status == "eligible"


def test_cancel_requires_the_csrf_token(configured_h4):  # noqa: F811
    s, payout, _ = build_manual(prefix="console-cancel-csrf")
    payout = _drive(payout, s.admin, "processing")
    before = _state(payout)
    url = _url(payout)
    browser = Client(enforce_csrf_checks=True)
    staff_login(browser, s.admin)

    assert browser.post(url, _payload(payout)).status_code == 403
    assert _state(payout) == before

    page = browser.get(url)
    assert page.status_code == 200
    data = _payload(payout)
    data["csrfmiddlewaretoken"] = page.context["csrf_token"]
    done = browser.post(url, data)
    assert done.status_code == 302
    payout.refresh_from_db()
    assert payout.status == "eligible"


def test_replaying_the_same_cancel_changes_nothing(configured_h4):  # noqa: F811
    s, payout, _ = build_manual(prefix="console-cancel-replay")
    payout = _drive(payout, s.admin, "processing")
    client = Client()
    staff_login(client, s.admin)
    url = _url(payout)
    data = _payload(payout)

    assert client.post(url, data).status_code == 302
    after_first = _state(payout)
    assert after_first["audits"] == 1

    assert client.post(url, data).status_code == 302
    assert _state(payout) == after_first

    conflict = client.post(url, {**data, "reason": "A different reason"})
    assert conflict.status_code == 200
    body = conflict.content.decode()
    assert REFUSED in body
    assert "already cancelled with a different reason" in body
    assert _state(payout) == after_first


def test_bad_attestation_or_reason_is_refused_visibly(configured_h4):  # noqa: F811
    s, payout, _ = build_manual(prefix="console-cancel-attest")
    payout = _drive(payout, s.admin, "processing")
    before = _state(payout)
    client = Client()
    staff_login(client, s.admin)
    url = _url(payout)

    missing = _payload(payout)
    missing.pop("unsent")
    for data, detail in (
        (missing, "Tick the attestation"),
        (_payload(payout, unsent="true"), "Tick the attestation"),
        (_payload(payout, reason=""), "1 to 500 characters"),
        (_payload(payout, reason="   "), "1 to 500 characters"),
        (_payload(payout, reason="x" * 501), "1 to 500 characters"),
    ):
        refused = client.post(url, data)
        assert refused.status_code == 200
        body = refused.content.decode()
        assert REFUSED in body and detail in body
        # Refused inside the question, which stays open.
        dialog = body[body.index('role="dialog"'):]
        assert REFUSED in dialog and detail in dialog
        assert "Cancel unsent payout" in body
        assert _state(payout) == before


def test_hold_hides_the_control_and_refuses_the_cancel(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="console-cancel-hold")
    payout = _drive(payout, s.admin, "processing")
    open_hold(
        actor=s.admin,
        payout_id=payout.pk,
        kind="manual",
        reason_code="qa_review",
        source_reference="qa",
    )
    payout.refresh_from_db()
    before = _state(payout)
    client = Client()
    staff_login(client, s.admin)
    url = _url(payout)

    page = client.get(url)
    assert page.status_code == 200
    assert "Cancel unsent payout" not in page.content.decode()
    assert "No transfer action available to you" in page.content.decode()
    assert "Send exactly this amount" not in page.content.decode()

    refused = client.post(url, _payload(payout))
    assert refused.status_code == 200
    body = refused.content.decode()
    assert REFUSED in body
    assert "A Finance hold is stopping this payout." in body
    assert _state(payout) == before


CODE_LINK = "Enter a two-step code"
KEPT = "What you typed was kept."


def _expire_code(client, user):
    verify_session(client, user, at=timezone.now() - timedelta(minutes=11))


def _code_href(back):
    return f'href="{reverse("admin_console:two-step-verify")}?{urlencode({"next": back})}"'


def test_reading_without_a_recent_code_offers_a_link_instead_of_the_cancel_fields(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="console-cancel-read")
    payout = _drive(payout, s.admin, "processing")
    client = Client()
    client.force_login(s.admin)
    _expire_code(client, s.admin)
    url = _url(payout)

    page = client.get(f"{url}?q=parcel&mode=test")
    assert page.status_code == 200
    assert page["Cache-Control"] == "no-store, private"
    body = page.content.decode()
    assert CODE_LINK in body
    back = f"{url}?mode=test&q=parcel#st-cancel-head"
    assert _code_href(back) in body
    assert 'name="unsent"' not in body
    assert 'id="st-cancel-reason"' not in body
    assert 'value="cancel_unsent"' not in body
    # Asking for the question by address opens nothing without a recent code.
    asked = _ask(client, url)
    assert 'role="dialog"' not in asked and 'value="cancel_unsent"' not in asked
    # The code pages accept that return address, query and anchor included.
    followed = client.get(
        f"{reverse('admin_console:two-step-verify')}?{urlencode({'next': back})}",
        follow=True,
    )
    assert followed.context["next_url"] == back

    verify_session(client, s.admin)
    body = client.get(url).content.decode()
    assert CODE_LINK not in body
    assert 'value="cancel_unsent"' in _ask(client, url)


def test_code_running_out_keeps_only_the_reason_and_never_the_confirmation(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="console-cancel-kept")
    payout = _drive(payout, s.admin, "processing")
    before = _state(payout)
    client = Client()
    staff_login(client, s.admin)
    url = _url(payout)
    _expire_code(client, s.admin)

    data = _payload(payout, csrfmiddlewaretoken="c" * 64, extra="not kept")
    refused = client.post(url, data)
    assert refused.status_code == 302
    assert refused["Location"] == (
        f"{reverse('admin_console:two-step-verify')}?"
        f"{urlencode({'next': f'{url}#st-cancel-head'})}"
    )
    assert _state(payout) == before
    kept = client.session[KEPT_FORM_KEY]
    assert kept == {
        "user": s.admin.pk,
        "path": url,
        "at": kept["at"],
        "fields": {"reason": [REASON]},
    }

    # Looking at the page before entering the code loses nothing.
    assert CODE_LINK in client.get(url).content.decode()
    assert client.session[KEPT_FORM_KEY] == kept

    verify_session(client, s.admin)
    body = client.get(url).content.decode()
    assert 'role="dialog"' in body
    assert KEPT in body
    assert f'maxlength="500">{REASON}</textarea>' in body
    assert '<input type="checkbox" name="unsent" id="st-cancel-unsent" required>' in body
    assert KEPT_FORM_KEY not in client.session
    assert _state(payout) == before
    again = client.get(url).content.decode()
    assert KEPT not in again and REASON not in again

    assert client.post(url, _payload(payout)).status_code == 302
    assert _state(payout)["audits"] == 1


def test_no_code_link_without_the_cancel_capability_or_on_an_own_case(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="console-cancel-nolink")
    payout = _drive(payout, s.admin, "processing")
    before = _state(payout)
    url = _url(payout)
    client = Client()

    reader = make_user("console-cancel-reader@example.test", is_staff=True)
    group = Group.objects.create(name="console-cancel-reader")
    group.permissions.add(
        *Permission.objects.filter(
            content_type__app_label="admin_panel",
            codename__in=(
                "view_payouts",
                "view_payout_sensitive",
                "view_payout_evidence",
            ),
        )
    )
    reader.groups.add(group)
    client.force_login(reader)
    _expire_code(client, reader)
    page = client.get(url)
    assert page.status_code == 200
    body = page.content.decode()
    assert CODE_LINK not in body and "st-cancel-head" not in body
    assert client.post(url, _payload(payout)).status_code == 403
    assert KEPT_FORM_KEY not in client.session

    for party in (s.sender, s.traveler):
        assign_admin_roles(party, ["finance"])
        client.force_login(party)
        _expire_code(client, party)
        page = client.get(url)
        assert page.status_code == 200
        body = page.content.decode()
        assert CODE_LINK not in body and "st-cancel-head" not in body
    assert _state(payout) == before
