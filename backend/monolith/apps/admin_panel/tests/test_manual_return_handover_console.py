"""Console UI tests for bank returns, operator handovers, and release reasons."""

from __future__ import annotations

from datetime import timedelta
from io import BytesIO
from urllib.parse import urlencode

import pytest
from django.contrib.auth.models import Group, Permission
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import Client, override_settings
from django.urls import reverse
from django.utils import timezone
from pypdf import PdfWriter

from apps.admin_panel.console_two_step import KEPT_FORM_KEY
from apps.admin_panel.models import AdminAuditLog
from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.tests.two_step_helpers import staff_login, verify_session
from apps.finance.models import LedgerTransaction
from apps.finance.payout_domain import open_hold
from apps.finance.payout_manual import begin, prepare
from apps.finance.payout_manual_profiles import review_profile
from apps.finance.tests.factories import make_user
from apps.finance.tests.test_manual_cancel import _drive
from apps.finance.tests.test_manual_eur_payouts import (
    build_funded_manual_eur,
    deliver_and_release,
)
from apps.finance.tests.test_manual_return_handover_audit import _submit_details
from apps.finance.tests.test_phase8fh4_manual import (  # noqa: F401
    build_manual,
    configured_h4,
    image_upload,
)

pytestmark = pytest.mark.django_db

RETURN_REASON = "Bank return notice confirms full EUR amount returned."
HANDOVER_REASON = "Operator away on leave; taking over this payout."
RELEASE_REASON = "Need another operator to check this account first."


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


def _pdf_upload(name="return-notice.pdf"):
    writer = PdfWriter()
    writer.add_blank_page(100, 100)
    buf = BytesIO()
    writer.write(buf)
    return SimpleUploadedFile(name, buf.getvalue(), content_type="application/pdf")


def _finance_user(prefix):
    user = make_user(f"{prefix}@example.test", is_staff=True, is_email_verified=True)
    assign_admin_roles(user, ["finance"])
    return type(user).objects.get(pk=user.pk)


def _expire_code(client, user):
    verify_session(client, user, at=timezone.now() - timedelta(minutes=11))


def _eur_payout(prefix):
    scenario, payout, *_ = build_funded_manual_eur(prefix)
    return scenario, deliver_and_release(scenario, payout)


def test_console_bank_return_records_opens_document_and_scopes_evidence(
    configured_h4,  # noqa: F811
):
    s1, p1 = _eur_payout("console-return-1")
    s2, p2 = _eur_payout("console-return-2")
    p1 = _drive(p1, s1.admin, "paid")
    p2 = _drive(p2, s1.admin, "processing")
    original = LedgerTransaction.objects.get(key=f"payout:{p1.pk}")
    client = Client()
    staff_login(client, s1.admin)

    # Processing payout does NOT offer "The bank sent the money back".
    proc_body = client.get(_url(p2)).content.decode()
    assert "The bank sent the money back" not in proc_body
    assert "Cancel it, because nothing was sent" in proc_body

    # Paid payout offers both options in "If something is wrong".
    url = _url(p1)
    body = client.get(url).content.decode()
    assert "The bank sent the money back" in body
    assert "Cancel it, because nothing was sent" in body
    assert f'href="{url}?ask=return"' in body
    assert 'value="record_returned"' not in body

    # Asking opens the multipart dialog with explicit full-amount / hold wording.
    asked = client.get(url, {"ask": "return"}).content.decode()
    assert 'role="dialog"' in asked
    assert 'enctype="multipart/form-data"' in asked
    assert "data-once" in asked
    assert "put a hold on this payout instead" in asked
    assert 'name="return_evidence"' in asked
    assert 'name="returned"' in asked

    # Missing file / tick / reason refused visibly inside dialog.
    bad = client.post(
        url,
        {
            "action": "record_returned",
            "state_version": str(p1.state_version),
            "sequence": "1",
            "reason": RETURN_REASON,
            "returned": "on",
        },
    )
    assert bad.status_code == 200
    bad_body = bad.content.decode()
    assert "Recording the bank return was refused." in bad_body
    assert "Attach the bank document" in bad_body
    assert 'role="dialog"' in bad_body

    # Valid submission with PDF bank document succeeds and reverses ledger.
    done = client.post(
        url,
        {
            "action": "record_returned",
            "state_version": str(p1.state_version),
            "sequence": "1",
            "reason": RETURN_REASON,
            "returned": "on",
            "return_evidence": _pdf_upload(),
        },
        follow=True,
    )
    assert done.redirect_chain[0][1] == 302
    assert done.redirect_chain[0][0].endswith("#st-timeline-head")
    p1.refresh_from_db()
    assert p1.status == "eligible"
    assert LedgerTransaction.objects.filter(reverses_id=original.pk).exists()
    shown = done.content.decode()
    assert "Bank return recorded." in shown
    assert "Bank sent the transfer back" in shown
    assert "Bank return documents" in shown
    assert "View return document" in shown

    # Return document can be opened from p1 via _scoped_evidence, and is 404 on p2.
    ret_event = p1.events.get(reason_code="manual_transfer_returned")
    ref = ret_event.evidence.public_reference
    ev_resp = client.get(reverse("admin_console:payout-evidence", args=[p1.pk, ref]))
    assert ev_resp.status_code == 200
    assert ev_resp["Content-Type"] == "application/pdf"
    assert ev_resp["Cache-Control"] == "no-store, private"
    assert ev_resp.content.startswith(b"%PDF-")
    assert (
        client.get(reverse("admin_console:payout-evidence", args=[p2.pk, ref])).status_code
        == 404
    )


def test_console_return_and_handover_two_step_kept_reason(configured_h4):  # noqa: F811
    s, payout = _eur_payout("console-2fa-keep")
    op_a = s.admin
    op_b = _finance_user("console-2fa-b")
    payout = _drive(payout, op_a, "sent")
    url = _url(payout)

    client = Client()
    client.force_login(op_b)
    _expire_code(client, op_b)

    # Without a fresh code, links point to two-step verify with the right section anchor.
    body = client.get(url).content.decode()
    assert "Enter a two-step code" in body
    assert urlencode({"next": f"{url}#st-return-head"}) in body
    assert urlencode({"next": f"{url}#st-handover-head"}) in body
    assert 'role="dialog"' not in client.get(url, {"ask": "return"}).content.decode()
    assert 'role="dialog"' not in client.get(url, {"ask": "handover"}).content.decode()

    # Posting record_returned with expired code keeps action + reason only.
    refused = client.post(
        url,
        {
            "action": "record_returned",
            "state_version": str(payout.state_version),
            "sequence": "1",
            "reason": RETURN_REASON,
            "returned": "on",
            "return_evidence": image_upload(),
        },
    )
    assert refused.status_code == 302
    assert client.session[KEPT_FORM_KEY]["fields"] == {
        "action": ["record_returned"],
        "reason": [RETURN_REASON],
    }

    verify_session(client, op_b)
    reopened = client.get(url).content.decode()
    assert 'role="dialog"' in reopened
    assert 'name="action" value="record_returned"' in reopened
    assert f">{RETURN_REASON}</textarea>" in reopened
    assert "What you typed was kept." in reopened
    assert KEPT_FORM_KEY not in client.session

    # Same kept-reason flow for take_over.
    _expire_code(client, op_b)
    refused_ho = client.post(
        url,
        {
            "action": "take_over",
            "state_version": str(payout.state_version),
            "sequence": "1",
            "reason": HANDOVER_REASON,
            "checked": "on",
        },
    )
    assert refused_ho.status_code == 302
    assert client.session[KEPT_FORM_KEY]["fields"] == {
        "action": ["take_over"],
        "reason": [HANDOVER_REASON],
    }
    verify_session(client, op_b)
    reopened_ho = client.get(url).content.decode()
    assert 'role="dialog"' in reopened_ho
    assert 'name="action" value="take_over"' in reopened_ho
    assert f">{HANDOVER_REASON}</textarea>" in reopened_ho
    assert "I checked Wassla’s bank account to see if this transfer was already sent." in reopened_ho


def test_console_take_over_workflow_including_committed_tick_and_held_claim(
    configured_h4,  # noqa: F811
):
    s, payout = _eur_payout("console-handover")
    op_a = s.admin
    op_b = _finance_user("console-handover-b")
    op_c = _finance_user("console-handover-c")
    prepare(actor=op_a, payout_id=payout.pk, expected_state_version=payout.state_version)
    payout.refresh_from_db()
    url = _url(payout)

    # Reader without cancel_manual_payouts never sees Take over.
    reader = make_user("console-ho-reader@example.test", is_staff=True)
    group = Group.objects.create(name="console-ho-reader")
    group.permissions.add(
        *Permission.objects.filter(
            content_type__app_label="admin_panel",
            codename__in=("view_payouts", "view_payout_sensitive", "view_payout_evidence"),
        )
    )
    reader.groups.add(group)
    rc = Client()
    staff_login(rc, reader)
    rbody = rc.get(url).content.decode()
    assert "Take over this payout" not in rbody
    assert rc.post(url, {"action": "take_over", "sequence": "1", "state_version": str(payout.state_version), "reason": HANDOVER_REASON}).status_code == 403

    # Operator B sees the way out on "Only the claiming operator..." and takes over prepared claim without bank-check tick.
    cb = Client()
    staff_login(cb, op_b)
    bpage = cb.get(url).content.decode()
    assert "unless you take over this payout." in bpage
    assert "Take over this payout" in bpage
    asked_prep = cb.get(url, {"ask": "handover"}).content.decode()
    assert 'name="action" value="take_over"' in asked_prep
    assert 'name="checked"' not in asked_prep

    ho1 = cb.post(
        url,
        {
            "action": "take_over",
            "state_version": str(payout.state_version),
            "sequence": "1",
            "reason": HANDOVER_REASON,
        },
        follow=True,
    )
    assert ho1.status_code == 200
    assert "You took over this payout." in ho1.content.decode()
    assert "You are processing this" in ho1.content.decode()

    # B starts transfer and opens a hold; C still sees Take over (with bank check tick required).
    begin(actor=op_b, payout_id=payout.pk, sequence=1)
    open_hold(
        actor=op_b,
        payout_id=payout.pk,
        kind="manual",
        reason_code="manual_transfer_review",
        source_reference="qa-hold",
    )
    payout.refresh_from_db()

    cc = Client()
    staff_login(cc, op_c)
    cpage = cc.get(url).content.decode()
    assert "Take over this payout" in cpage
    asked_comm = cc.get(url, {"ask": "handover"}).content.decode()
    assert "I checked Wassla’s bank account to see if this transfer was already sent." in asked_comm
    assert 'name="checked"' in asked_comm

    # Without bank check tick -> refused visibly.
    no_tick = cc.post(
        url,
        {
            "action": "take_over",
            "state_version": str(payout.state_version),
            "sequence": "1",
            "reason": HANDOVER_REASON,
        },
    )
    assert no_tick.status_code == 200
    assert "Taking over this payout was refused." in no_tick.content.decode()

    # With bank check tick -> succeeds even while hold is active.
    ho2 = cc.post(
        url,
        {
            "action": "take_over",
            "state_version": str(payout.state_version),
            "sequence": "1",
            "reason": HANDOVER_REASON,
            "checked": "on",
        },
        follow=True,
    )
    assert ho2.status_code == 200
    payout.refresh_from_db()
    assert payout.attempts.get(sequence=1).operator_id == op_c.pk


def test_console_give_it_back_has_reason_field_in_both_places_and_validates(
    configured_h4,  # noqa: F811
):
    s, payout = _eur_payout("console-give-back")
    client = Client()
    staff_login(client, s.admin)
    url = _url(payout)

    # Place 1: unblocked scheduled payout (step 2).
    prepare(actor=s.admin, payout_id=payout.pk, expected_state_version=payout.state_version)
    page = client.get(url).content.decode()
    assert 'id="st-release-reason"' in page
    assert 'name="reason"' in page

    bad = client.post(url, {"action": "release", "sequence": "1", "reason": "   "})
    assert bad.status_code == 200
    assert "Releasing the claim was refused." in bad.content.decode()
    payout.refresh_from_db()
    assert payout.status == "scheduled"

    ok = client.post(
        url,
        {"action": "release", "sequence": "1", "reason": RELEASE_REASON},
        follow=True,
    )
    assert ok.status_code == 200
    payout.refresh_from_db()
    assert payout.status == "eligible"
    audit = AdminAuditLog.objects.get(
        action="payout.manual_preparation_released", target_id=str(payout.pk)
    )
    assert audit.reason == RELEASE_REASON

    # Place 2: blocked scheduled payout (hold opened after claim).
    prepare(actor=s.admin, payout_id=payout.pk, expected_state_version=payout.state_version)
    open_hold(
        actor=s.admin,
        payout_id=payout.pk,
        kind="manual",
        reason_code="manual_transfer_review",
        source_reference="qa-block",
    )
    blocked_page = client.get(url).content.decode()
    assert 'id="st-release-blocked-reason"' in blocked_page

    bad2 = client.post(url, {"action": "release", "sequence": "2", "reason": ""})
    assert bad2.status_code == 200
    assert "Releasing the claim was refused." in bad2.content.decode()

    ok2 = client.post(
        url,
        {"action": "release", "sequence": "2", "reason": "Blocked claim released"},
        follow=True,
    )
    assert ok2.status_code == 200
    payout.refresh_from_db()
    assert payout.status == "eligible"


def test_console_offers_the_corrected_details_before_the_claim(configured_h4):  # noqa: F811
    s, payout, method, _, admin, _ = build_funded_manual_eur("console-fix")
    payout = _drive(deliver_and_release(s, payout), admin, "sent")
    client = Client()
    staff_login(client, admin)
    url = _url(payout)
    client.post(
        url,
        {
            "action": "record_returned",
            "state_version": str(payout.state_version),
            "sequence": "1",
            "reason": RETURN_REASON,
            "returned": "on",
            "return_evidence": _pdf_upload(),
        },
    )
    assert 'value="prepare"' in client.get(url).content.decode()

    new = _submit_details(s.traveler, method, "9876543219876543219")
    page = client.get(url).content.decode()
    assert "once Finance has approved it" in page
    assert 'value="use_new_details"' not in page
    review_profile(
        actor=admin, reference=new.dzd_profile_revision.public_reference, approve=True
    )

    page = client.get(url).content.decode()
    assert 'value="prepare"' not in page
    assert 'value="use_new_details"' in page
    payout.refresh_from_db()
    refused = client.post(
        url, {"action": "prepare", "state_version": str(payout.state_version)}
    ).content.decode()
    assert "Use the new details before you claim it." in refused

    done = client.post(
        url,
        {"action": "use_new_details", "state_version": str(payout.state_version)},
        follow=True,
    ).content.decode()
    assert "This payout now goes to the new bank details." in done
    assert "The traveler corrected these details and Finance approved them." in done
    assert 'value="prepare"' in done
