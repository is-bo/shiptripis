"""Phase J1.2 — the DZD review workflow, and the reads it must not slow down.

Three things are asserted here and nothing else:

* **The review surface exists and is bounded.** Before J1.2 a Traveler could
  submit a CCP account and a crossed cheque and nothing in the console said so;
  the only reachable decision was "approve", and only from a payout that already
  existed. What is tested is that the queue exists, that it says what is
  waiting, that all three outcomes are recordable, that each one is immutable
  and that nobody outside Finance can reach any of it.

* **No account value escapes the list.** H4.1's rule holds here: the queue shows
  no CCP number and no RIP, masked or otherwise, and the detail page shows them
  only inside the audited reveal.

* **The queue is cheap.** It is opened far more often than it is acted on, and
  the H5 control-plane snapshot behind the Finance dashboard costs roughly
  ninety queries. A bound is asserted rather than a wall-clock time, because a
  wall clock measures the machine and a query count measures the code.

H4's financial guarantees are not re-verified here and nothing in this file may
pass by weakening them; `test_phase8fh4_manual.py` still owns those.
"""

import pytest
from django.db import connection
from django.test import Client, override_settings
from django.test.utils import CaptureQueriesContext
from django.urls import reverse

from apps.admin_panel.console_payout_reviews import awaiting_review_count
from apps.admin_panel.permissions import assign_admin_roles
from apps.finance.models import PayoutProfileReview, TravelerPayoutMethod
from apps.finance.payout_evidence import upload_evidence
from apps.finance.payout_manual_profiles import approved_profile, review_profile
from apps.finance.payout_mobile import dzd_method, setup_gate
from apps.finance.payout_profiles import (
    assign_identity_review,
    attest_identity,
    set_preference,
    submit_dzd_profile,
)

from .factories import build_scenario, ccp_rip
from .test_phase8fh4_manual import configured_h4, image_upload  # noqa: F401
from apps.admin_panel.tests.two_step_helpers import staff_login


pytestmark = pytest.mark.usefixtures("simulated_stripe")

SECRET_CCP = "6283749105"
SECRET_RIP = ccp_rip(SECRET_CCP)


@pytest.fixture(autouse=True)
def console_staticfiles(settings):
    # Render assertions must not depend on a pre-existing collectstatic manifest.
    with override_settings(
        STORAGES={
            **settings.STORAGES,
            "staticfiles": {
                "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
            },
        }
    ):
        yield


def build_profile(prefix, *, attested=True):
    """One Traveler with a submitted DZD profile, and optionally an identity.

    `attested=False` is the state every real submission starts in: the Traveler
    has sent their details and nobody has yet established that the account
    holder is them.
    """

    with override_settings(PAYOUT_PROFILES_ENABLED=False):
        scenario = build_scenario(prefix=prefix)
    assign_admin_roles(scenario.admin, ["finance"])
    scenario.traveler.role = "traveler"
    scenario.traveler.save(update_fields=["role"])
    set_preference(
        actor=scenario.traveler, currency="DZD", enabled=True, expected_revision=0
    )
    proof = upload_evidence(actor=scenario.traveler, upload=image_upload())
    method = submit_dzd_profile(
        actor=scenario.traveler,
        expected_revision=1,
        first_name="QA",
        last_name="Synthetic",
        ccp_number=SECRET_CCP,
        ccp_key="00",
        rip=SECRET_RIP,
        proof_reference=proof.public_reference,
    )
    if attested:
        assign_admin_roles(scenario.outsider, ["trust_verification"])
        assignment = assign_identity_review(
            actor=scenario.admin,
            traveler_id=scenario.traveler.pk,
            reviewer_id=scenario.outsider.pk,
        )
        attest_identity(
            actor=scenario.outsider,
            assignment_reference=assignment.public_reference,
            given_name="QA",
            family_name="Synthetic",
        )
    return scenario, method.current_version.dzd_profile_revision


def finance_client(scenario):
    client = Client()
    staff_login(client, scenario.admin)
    return client


def detail_url(profile):
    return reverse(
        "admin_console:payout-review-detail", args=[profile.public_reference]
    )


# ---------------------------------------------------------------------------
# The queue
# ---------------------------------------------------------------------------


@pytest.mark.django_db
def test_a_submitted_profile_is_visible_countable_and_carries_no_account_value(
    configured_h4,  # noqa: F811
):
    scenario, profile = build_profile("j12-queue")

    # The number the Finance Overview publishes under Needs attention.
    assert awaiting_review_count() == 1

    body = finance_client(scenario).get(
        reverse("admin_console:payout-reviews")
    ).content.decode()
    assert "Payout method reviews" in body
    assert scenario.traveler.email in body
    # J6.4: the row is the Traveler, the submission date, the state and Review.
    # Revision numbers moved under the review page's Details.
    assert reverse(
        "admin_console:payout-review-detail", args=[profile.public_reference]
    ) in body
    assert "Waiting for review" in body

    # H4.1's list rule, unchanged: no account data reaches a list, masked or
    # otherwise. A list is read over shoulders and screenshotted into chat, so
    # not even the mask that the detail page shows belongs here.
    assert SECRET_CCP not in body
    assert SECRET_RIP not in body
    assert "••••" not in body


@pytest.mark.django_db
def test_the_queue_separates_finances_move_from_the_travelers(
    configured_h4,  # noqa: F811
):
    scenario, profile = build_profile("j12-buckets")
    client = finance_client(scenario)

    client.post(detail_url(profile), {"action": "decide", "decision": "needs_attention"})

    # A profile sent back for correction is the Traveler's move. Counting it as
    # work waiting on Finance is how a real submission waits behind a queue
    # nobody is working.
    assert awaiting_review_count() == 0
    correction = client.get(
        reverse("admin_console:payout-reviews") + "?bucket=correction"
    ).content.decode()
    assert scenario.traveler.email in correction
    waiting = client.get(
        reverse("admin_console:payout-reviews") + "?bucket=waiting"
    ).content.decode()
    assert scenario.traveler.email not in waiting


# ---------------------------------------------------------------------------
# The decisions
# ---------------------------------------------------------------------------


@pytest.mark.django_db
def test_all_three_decisions_are_recordable_and_each_one_is_kept(
    configured_h4,  # noqa: F811
):
    scenario, profile = build_profile("j12-decide")
    client = finance_client(scenario)
    url = detail_url(profile)

    for decision, expected_reason in (
        ("needs_attention", "profile_correction_required"),
        ("rejected", "profile_rejected"),
        ("approved", ""),
    ):
        client.post(url, {"action": "decide", "decision": decision})
        method = TravelerPayoutMethod.objects.get(pk=profile.method_id)
        assert method.status_reason == expected_reason, decision
        assert method.status == ("ready" if decision == "approved" else "needs_review")

    # Immutable: three appended rows, in order, none replacing another. The
    # revision itself is untouched by any of them.
    recorded = list(
        PayoutProfileReview.objects.filter(profile=profile)
        .order_by("pk")
        .values_list("status", flat=True)
    )
    assert recorded == ["needs_attention", "rejected", "approved"]
    profile.refresh_from_db()
    assert profile.sequence == 1
    assert approved_profile(profile) is True

    history = client.get(url).content.decode()
    assert history.count("Correction requested") >= 1
    assert history.count("Rejected") >= 1


@pytest.mark.django_db
def test_no_decision_is_offered_or_accepted_without_an_attested_identity(
    configured_h4,  # noqa: F811
):
    scenario, profile = build_profile("j12-identity", attested=False)
    client = finance_client(scenario)
    url = detail_url(profile)

    page = client.get(url).content.decode()
    assert "Identity check required" in page
    assert 'name="decision"' not in page
    # J6.4: says whose move it is. With nobody holding identity-review access
    # there is no one to ask, and the page says that instead of a dead form.
    assert "Trust &amp; Verification or a Super Admin" in page
    assert "Nobody can do this yet" in page

    # And the server refuses it independently of what the page offered.
    client.post(url, {"action": "decide", "decision": "approved"})
    assert not PayoutProfileReview.objects.filter(profile=profile).exists()
    assert awaiting_review_count() == 1


@pytest.mark.django_db
def test_an_approval_over_a_name_difference_needs_explicit_acceptance(
    configured_h4,  # noqa: F811
):
    scenario, profile = build_profile("j12-names", attested=False)
    assign_admin_roles(scenario.outsider, ["trust_verification"])
    assignment = assign_identity_review(
        actor=scenario.admin,
        traveler_id=scenario.traveler.pk,
        reviewer_id=scenario.outsider.pk,
    )
    attest_identity(
        actor=scenario.outsider,
        assignment_reference=assignment.public_reference,
        given_name="Someone",
        family_name="Different",
    )
    client = finance_client(scenario)
    url = detail_url(profile)

    # J6.4: the console no longer lets a click on Approve quietly become a
    # correction request sent to the Traveler. Without the acceptance it
    # records nothing and says why.
    refused = client.post(
        url, {"action": "decide", "decision": "approved"}, follow=True
    ).content.decode()
    assert "differs from the verified identity" in refused
    assert not PayoutProfileReview.objects.filter(profile=profile).exists()

    # The domain rule itself is unchanged: called directly, an approval over a
    # name difference is still recorded as a correction request.
    review_profile(
        actor=scenario.admin, reference=profile.public_reference, decision="approved"
    )
    assert (
        PayoutProfileReview.objects.filter(profile=profile)
        .order_by("-pk")
        .first()
        .status
        == "needs_attention"
    )

    client.post(
        url,
        {
            "action": "decide",
            "decision": "approved",
            "accept_name_difference": "on",
        },
    )
    assert (
        PayoutProfileReview.objects.filter(profile=profile)
        .order_by("-pk")
        .first()
        .status
        == "approved"
    )


# ---------------------------------------------------------------------------
# Who may reach any of it
# ---------------------------------------------------------------------------


@pytest.mark.django_db
@pytest.mark.parametrize("role", ["ops", "support", "trust_verification"])
def test_only_finance_and_super_reach_the_review_surface(role, configured_h4):  # noqa: F811
    scenario, profile = build_profile(f"j12-role-{role}")
    assign_admin_roles(scenario.outsider, [role])
    client = Client()
    staff_login(client, scenario.outsider)

    for url in (
        reverse("admin_console:payout-reviews"),
        detail_url(profile),
        reverse(
            "admin_console:payout-review-evidence", args=[profile.public_reference]
        ),
    ):
        assert client.get(url).status_code == 403, url

    # And a decision cannot be posted past the page either.
    client.post(detail_url(profile), {"action": "decide", "decision": "approved"})
    assert not PayoutProfileReview.objects.filter(profile=profile).exists()


@pytest.mark.django_db
def test_super_admin_reaches_it(configured_h4):  # noqa: F811
    scenario, profile = build_profile("j12-super")
    assign_admin_roles(scenario.outsider, ["super_admin"])
    client = Client()
    staff_login(client, scenario.outsider)
    assert client.get(reverse("admin_console:payout-reviews")).status_code == 200
    assert client.get(detail_url(profile)).status_code == 200


@pytest.mark.django_db
def test_the_destination_is_masked_until_a_deliberate_audited_reveal(
    configured_h4,  # noqa: F811
):
    scenario, profile = build_profile("j12-reveal")
    client = finance_client(scenario)
    url = detail_url(profile)

    masked = client.get(url)
    assert masked["Cache-Control"] == "no-store, private"
    body = masked.content.decode()
    assert SECRET_CCP not in body and SECRET_RIP not in body
    assert f"•••• {SECRET_CCP[-4:]}" in body

    revealed = client.post(url, {"action": "reveal"})
    assert revealed["Cache-Control"] == "no-store, private"
    shown = revealed.content.decode()
    assert SECRET_CCP in shown and SECRET_RIP in shown
    assert "this open was audited" in shown.lower()

    # A reveal is never reachable by re-reading the page.
    assert SECRET_CCP not in client.get(url).content.decode()


@pytest.mark.django_db
def test_the_cheque_is_served_only_through_its_own_profile(configured_h4):  # noqa: F811
    scenario, profile = build_profile("j12-cheque")
    client = finance_client(scenario)
    response = client.get(
        reverse("admin_console:payout-review-evidence", args=[profile.public_reference])
    )
    assert response.status_code == 200
    assert response["Cache-Control"] == "no-store, private"
    assert response["X-Content-Type-Options"] == "nosniff"
    assert response["Referrer-Policy"] == "no-referrer"

    # A payout-method reference is not an evidence reference, and neither is a
    # random uuid: there is no route from this view to an arbitrary document.
    assert (
        client.get(
            reverse(
                "admin_console:payout-review-evidence",
                args=[profile.method.public_reference],
            )
        ).status_code
        == 404
    )


# ---------------------------------------------------------------------------
# What the Traveler is told afterwards
# ---------------------------------------------------------------------------


@pytest.mark.django_db
def test_the_traveler_sees_a_safe_distinct_state_for_each_outcome(
    configured_h4,  # noqa: F811
):
    scenario, profile = build_profile("j12-traveler")

    def projected():
        method = TravelerPayoutMethod.objects.select_related(
            "current_version__dzd_profile_revision"
        ).get(pk=profile.method_id)
        return dzd_method(method, setup_gate(scenario.traveler))

    assert projected()["state"] == "pending_review"

    review_profile(
        actor=scenario.admin,
        reference=profile.public_reference,
        decision="needs_attention",
    )
    correction = projected()
    assert correction["state"] == "needs_attention"
    assert correction["profile"]["review_state"] == "needs_attention"

    review_profile(
        actor=scenario.admin, reference=profile.public_reference, decision="rejected"
    )
    rejected = projected()
    assert rejected["state"] == "needs_attention"
    # The one field that lets the Traveler's card tell the two apart, and the
    # only thing about the decision they are given.
    assert rejected["profile"]["review_state"] == "rejected"

    review_profile(
        actor=scenario.admin, reference=profile.public_reference, decision="approved"
    )
    ready = projected()
    assert ready["state"] == "ready" and ready["ready"] is True

    # Nothing a reviewer wrote or a reviewer's identity reaches the Traveler.
    flat = str(ready) + str(rejected) + str(correction)
    assert scenario.admin.email not in flat
    assert SECRET_CCP not in flat


# ---------------------------------------------------------------------------
# Cost
# ---------------------------------------------------------------------------


@pytest.mark.django_db
def test_the_review_queue_stays_cheap_and_bounded_as_it_fills(configured_h4):  # noqa: F811
    """A queue is opened far more often than it is acted on.

    Two properties, not one. **Flat**: ten submissions must not cost ten times
    one submission — that is the N+1 guard. **Bounded**: the rows on the page
    are a page, so the work does not grow with the queue at all. The bucket a
    profile is in is decided in SQL for exactly that reason; deriving it in a
    loop would mean reading every DZD payout method ever submitted to render
    twenty rows. The Finance dashboard beside this page costs roughly ninety
    queries for one control-plane snapshot, and this page must not become that.
    """

    scenario, _ = build_profile("j12-cost-0")
    client = finance_client(scenario)
    url = reverse("admin_console:payout-reviews")

    client.get(url)  # warm the session/permission reads
    with CaptureQueriesContext(connection) as one:
        assert client.get(url).status_code == 200

    for index in range(1, 10):
        build_profile(f"j12-cost-{index}")
    with CaptureQueriesContext(connection) as ten:
        response = client.get(url)
    assert response.status_code == 200

    # Generous on purpose: this is a regression guard, not a target. Session,
    # user and two permission reads are Django's; the page itself is the four
    # bucket counts in one GROUP BY, the paginator's COUNT, the page of rows,
    # the reviews prefetch and the two identity reads.
    assert len(one.captured_queries) <= 14, len(one.captured_queries)
    assert len(ten.captured_queries) == len(one.captured_queries)
    assert awaiting_review_count() == 10

    # Bounded: a page holds a page, and the rest is reachable rather than
    # rendered.
    page = response.context["page_obj"]
    assert page.paginator.per_page <= 25
    assert len(page.object_list) <= page.paginator.per_page


@pytest.mark.django_db
def test_the_queue_pages_rather_than_rendering_everything(configured_h4):  # noqa: F811
    from apps.admin_panel.console_payout_reviews import queue_page

    scenario, _ = build_profile("j12-page-0")
    for index in range(1, 4):
        build_profile(f"j12-page-{index}")

    first = queue_page("waiting", page_number=1, page_size=2)
    second = queue_page("waiting", page_number=2, page_size=2)
    assert first.paginator.count == 4
    assert len(first.object_list) == 2 and len(second.object_list) == 2
    # No row appears on two pages, and the order is stable.
    assert not {m.pk for m in first.object_list} & {m.pk for m in second.object_list}

    # An out-of-range or nonsense page is answered, not raised.
    assert queue_page("waiting", page_number="99", page_size=2).number == 2
    assert queue_page("waiting", page_number="not-a-number", page_size=2).number == 1


@pytest.mark.django_db
def test_the_queue_and_the_detail_agree_about_which_bucket_a_profile_is_in(
    configured_h4,  # noqa: F811
):
    """The bucket is derived twice — once in SQL, once in memory — so pin them.

    The queue filters, counts and pages in the database; the detail page starts
    from one profile whose reviews it has already loaded and answers in Python.
    A drift between the two would put a profile in one bucket on the list and
    another on its own page, which is the kind of disagreement nobody reports
    and everybody stops trusting.
    """

    from apps.admin_panel.console_payout_reviews import (
        _bucket,
        reviewable_methods,
    )

    scenario, profile = build_profile("j12-agree")

    def compare():
        method = reviewable_methods().get(pk=profile.method_id)
        profile.refresh_from_db()
        return method.bucket, _bucket(list(profile.reviews.order_by("pk")))

    sql, memory = compare()
    assert sql == memory == "waiting"

    for decision, expected in (
        ("needs_attention", "correction"),
        ("rejected", "rejected"),
        ("approved", "approved"),
    ):
        review_profile(
            actor=scenario.admin,
            reference=profile.public_reference,
            decision=decision,
        )
        sql, memory = compare()
        assert sql == memory == expected, decision


@pytest.mark.django_db
def test_the_overview_attention_count_is_one_indexed_query(configured_h4):  # noqa: F811
    build_profile("j12-count")
    with CaptureQueriesContext(connection) as captured:
        assert awaiting_review_count() == 1
    assert len(captured.captured_queries) == 1
