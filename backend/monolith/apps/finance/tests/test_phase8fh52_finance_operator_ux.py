"""H5.2 Finance operations: the five destinations, and what each one promises.

H5's economic logic is unchanged and `test_phase8fh5_control_plane` still owns
it; H5.1's own suite still owns the drilldown. What is asserted here is the
redesign's contract:

* the Overview carries at most five primary sections, no reconciliation table
  and no metric dictionary, and reaches the dinar queue in one click;
* needs-attention is present when there is something to act on, calm when there
  is not, and never the same visual weight as paid history;
* every cohort is a regrouping of H5's own stages, with no stage lost and no
  amount invented;
* the manual dinar queue shows the four cohorts and the safe row fields;
* the reconciliation page still carries all six comparisons, the mismatches,
  the warnings and the conservation counts;
* Finance and Super reach all five, and nobody else reaches any;
* no page leaks an account number and no page offers a way to move money.

**Each test builds one world and asks it everything.** Every case here needs a
funded, delivered, payable Deal driven through the real services, and each page
render is a full control-plane snapshot — roughly seventy annotated queries, by
design. One assertion per test would be the clearer shape, and it put the CI
Django job over its thirty-minute cap: five surfaces now render where one did.
So related assertions share a fixture, and each test name says which promise
its group covers.
"""

import re

import pytest
from django.db import connection
from django.test import Client, override_settings
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone
from django.utils.html import escape

from apps.parcels import tracking
from apps.admin_panel import finance_dashboard_labels as words
from apps.parcels.projection import parcel_title
from apps.admin_panel import finance_operations as ops
from apps.admin_panel.permissions import assign_admin_roles
from apps.core.admin_display import format_eur
from apps.finance.control_plane.definitions import OPERATION_STAGES
from apps.finance.control_plane.filters import Scope
from apps.finance.control_plane.snapshot import build_snapshot
from apps.finance.models import FinanceHold, Payout

from .payout_execution_harness import H3_SETTINGS, build_stripe_payout
from .test_phase8fh4_manual import build_manual, configured_h4  # noqa: F401
from .test_phase8fh5_control_plane import no_provider_network  # noqa: F401
from apps.admin_panel.tests.two_step_helpers import staff_login

pytestmark = [
    pytest.mark.django_db(transaction=True),
    pytest.mark.skipif(
        connection.vendor != "postgresql",
        reason="H5.2 renders H5 snapshots, which require PostgreSQL",
    ),
]

OVERVIEW = "/admin/finance/dashboard/"
PAYOUTS = "/admin/finance/payouts-hub/"
DZD = "/admin/finance/manual-dzd/"
EXCEPTIONS = "/admin/finance/exceptions/"
RECONCILIATION = "/admin/finance/reconciliation/"
PAGES = (OVERVIEW, PAYOUTS, DZD, EXCEPTIONS, RECONCILIATION)
ENABLED = {"FINANCE_DASHBOARD_ENABLED": True}

#: Anchored, because the product's own name contains "rip" and a bare substring
#: scan for account fields would flag every page title in the console.
SENSITIVE = (
    r"\bccp[_ -]?(account|key|number)\b",
    r"\brip\b",
    r"\biban\b",
    r"\baccount[_ ]?number\b",
    r"\bsk_(test|live)_",
)


@pytest.fixture(autouse=True)
def unhashed_static():
    """CI does not run collectstatic, so the hashed manifest does not exist."""

    with override_settings(
        STORAGES={
            "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
            "staticfiles": {
                "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
            },
        }
    ):
        yield


@pytest.fixture
def world():
    with override_settings(**H3_SETTINGS):
        yield build_stripe_payout(prefix="h52")


def staff(role, prefix):
    """A fresh operator per role.

    Reusing one account across the matrix does not work: elevating it to Super
    sets `is_superuser`, which `has_admin_permission` treats as a blanket yes,
    and every later role then passes every check.
    """

    from django.contrib.auth import get_user_model

    user = get_user_model().objects.create_user(
        username=f"{prefix}-{role}@example.com", email=f"{prefix}-{role}@example.com"
    )
    return signed_in(user, role)


def signed_in(user, role="finance"):
    assign_admin_roles(user, [role], elevate_super_admin=role == "super_admin")
    client = Client()
    staff_login(client, user)
    return client


def body(response):
    return response.content.decode()


def main(response):
    """Only the page's own markup: the admin shell carries a logout form."""

    text = body(response)
    start = text.index("<main")
    return text[start : text.index("</main>", start)]


def get(client, path, **params):
    with override_settings(**ENABLED):
        return client.get(path, {"mode": "test", **params})


def hold(payout, reference):
    return FinanceHold.objects.create(
        payout=payout, kind="manual", reason_code="qa", source_reference=reference
    )


# ---------------------------------------------------------------------------
# Cohorts are a regrouping of H5's own stages, not a new taxonomy.
# These two need no world: they assert the mapping itself.
# ---------------------------------------------------------------------------


def test_every_h5_stage_lands_in_exactly_one_payout_cohort():
    covered = [stage for _, _, stages in ops.PAYOUT_COHORTS for stage in stages]
    assert len(covered) == len(set(covered)), "a stage appears in two cohorts"
    assert set(covered) == set(OPERATION_STAGES), set(OPERATION_STAGES) ^ set(covered)


def test_every_open_stage_is_in_exactly_one_column_of_where_payouts_stand():
    covered = [stage for _, stages in ops.STAND_COLUMNS for stage in stages]
    assert len(covered) == len(set(covered)), "a stage appears in two columns"
    assert set(covered) == set(OPERATION_STAGES) - {"settled"}


def test_where_payouts_stand_counts_each_method_and_links_the_tab_that_holds_them():
    def row(rail, stage, count):
        return {
            "rail": rail,
            "operation_stage": stage,
            "count": count,
            "amount_eur_cents": 100 * count,
        }

    params = {"mode": "test"}
    stand = ops._stand(
        {
            "rail_operations": [
                row("manual_dzd", "claimed", 2),
                row("manual_eur", "claimed", 1),
                row("manual_eur", "transfer_processing", 1),
                row("stripe_eur", "blocked", 3),
                row("stripe_eur", "settled", 9),
            ]
        },
        params,
    )
    assert [line["name"] for line in stand] == [
        "Dinar, by hand",
        "Euro, by hand",
        "Euro, by Stripe",
    ]
    cells = {
        line["name"]: {cell["label"]: cell for cell in line["cells"]} for line in stand
    }
    assert cells["Dinar, by hand"]["Being sent"]["count"] == 2
    assert cells["Dinar, by hand"]["Being sent"]["url"] == f"{DZD}?mode=test&cohort=claimed"
    # Claimed and processing sit on two tabs, so the link is the method's whole list.
    assert cells["Euro, by hand"]["Being sent"]["count"] == 2
    assert cells["Euro, by hand"]["Being sent"]["url"] == f"{PAYOUTS}?mode=test&rail=manual_eur"
    assert cells["Euro, by Stripe"]["Stuck"]["url"] == (
        f"{PAYOUTS}?mode=test&rail=stripe_eur&cohort=attention"
    )
    # Paid is not an open stage, and nothing is invented for an empty cell.
    assert sum(cell["count"] for cell in cells["Euro, by Stripe"].values()) == 3
    assert cells["Euro, by Stripe"]["Not due yet"] == {
        "label": "Not due yet",
        "count": 0,
        "url": "",
    }
    unclassified = ops._stand(
        {"rail_operations": [row("legacy_unclassified", "held", 1)]}, params
    )[-1]
    assert unclassified["name"] == "Unclassified method"
    assert unclassified["url"] == f"{RECONCILIATION}?mode=test"
    assert not any(cell["url"] for cell in unclassified["cells"])


def test_no_cohort_invents_an_amount_h5_did_not_publish():
    """Adding two of H5's amounts together would publish a total H5 did not."""

    spanning = {
        "rail_operations": [
            {
                "rail": "stripe_eur",
                "operation_stage": "settled",
                "count": 2,
                "amount_eur_cents": 1000,
            },
            {
                "rail": "manual_dzd",
                "operation_stage": "settled",
                "count": 1,
                "amount_eur_cents": 500,
            },
        ]
    }
    paid = next(
        row
        for row in ops._cohorts(spanning, ops.PAYOUT_COHORTS)
        if row["key"] == "paid"
    )
    # Counts may be grouped: H5's stages are disjoint and a count is not a total.
    assert paid["count"] == 3
    assert paid["amount"] == ""
    assert [stage["amount"] for stage in paid["stages"]] == ["€10.00", "€5.00"]

    # One published figure behind the cohort, so that figure is shown verbatim.
    single = {"rail_operations": [spanning["rail_operations"][1]]}
    completed = next(
        row
        for row in ops._cohorts(single, ops.DZD_COHORTS, rail="manual_dzd")
        if row["key"] == "completed"
    )
    assert completed["amount"] == format_eur(500)


# ---------------------------------------------------------------------------
# Access, the flag, and what the navigation does in both of its states
# ---------------------------------------------------------------------------


def test_finance_and_super_reach_every_destination_and_the_flag_governs_all_five(world):
    s, _, _, _ = world

    for role, allowed in (
        ("finance", True),
        ("super_admin", True),
        ("support", False),
        ("ops", False),
        ("trust_verification", False),
    ):
        client = staff(role, "h52role")
        for path in PAGES:
            assert get(client, path).status_code == (200 if allowed else 403), (
                role,
                path,
            )

    client = signed_in(s.admin)
    # A route that answers 404 is indistinguishable from one never built.
    for path in PAGES:
        assert client.get(path, {"mode": "test"}).status_code == 404, path

    with override_settings(**ENABLED):
        shell = body(client.get(OVERVIEW, {"mode": "test"}))
    assert DZD in shell and RECONCILIATION in shell

    # Off, the raw payout and refund queues come back rather than vanishing:
    # they are not part of the control plane and must not disappear with it.
    off = body(client.get(reverse("admin_console:payouts")))
    assert DZD not in off and OVERVIEW not in off
    assert reverse("admin_console:payouts") in off
    assert reverse("admin_console:refunds") in off
    assert reverse("admin_console:ledger") in off


def test_finance_navigation_and_custom_role_fallbacks():
    from django.contrib.auth import get_user_model
    from django.contrib.auth.models import Group, Permission
    from django.test import RequestFactory

    from apps.admin_panel import console_menu
    from apps.admin_panel.permissions import admin_permission

    def operator(name, capabilities):
        user = get_user_model().objects.create_user(
            username=f"{name}@example.com", email=f"{name}@example.com", is_staff=True
        )
        group = Group.objects.create(name=name)
        for capability in capabilities:
            app_label, codename = admin_permission(capability).split(".")
            group.permissions.add(
                Permission.objects.get(
                    content_type__app_label=app_label, codename=codename
                )
            )
        user.groups.add(group)
        return user

    def finance(user):
        request = RequestFactory().get("/admin/")
        request.user = user
        return {
            item["label"]: {page.label: page.url for page in item["pages"]}
            for section in console_menu.menu(request)["sections"]
            if section["heading"] == "Finance"
            for item in section["items"]
        }

    full = operator(
        "finance-nav-full",
        (
            "view_finance_summary",
            "view_payment_attempts",
            "view_payouts",
            "issue_refunds",
            "review_payout_profiles",
            "reconcile_finance",
            "export_finance",
        ),
    )
    limited = operator("finance-nav-limited", ("view_payouts", "issue_refunds"))
    summary = operator("finance-nav-summary", ("view_finance_summary",))
    with override_settings(**ENABLED):
        nav = finance(full)
        assert list(nav) == [
            "Finance overview",
            "Payments",
            "Payouts",
            "Refunds",
            "Payout methods",
            "Accounting",
        ]
        urls = [url for pages in nav.values() for url in pages.values()]
        assert len(set(urls)) == len(urls)
        assert nav["Payouts"]["By hand"] == DZD
        assert nav["Payouts"]["Stopped"] == EXCEPTIONS
        assert nav["Accounting"]["Summary"] == RECONCILIATION
        assert nav["Accounting"]["Ledger"] == reverse("admin_console:ledger")
        assert nav["Accounting"]["Exports"] == reverse("admin_console:finance-exports")
        assert finance(limited) == {
            "Payouts": {"All": reverse("admin_console:payouts")},
            "Refunds": {"Refunds": reverse("admin_console:refunds")},
        }
        # Without the refund register, stopped refunds are still one tab away.
        assert "Refunds" not in finance(summary)
        assert finance(summary)["Payouts"]["Stopped"] == EXCEPTIONS
    with override_settings(FINANCE_DASHBOARD_ENABLED=False):
        nav = finance(full)
        assert "Finance overview" not in nav
        assert nav["Payouts"] == {"All": reverse("admin_console:payouts")}
        assert nav["Refunds"] == {"Refunds": reverse("admin_console:refunds")}
        assert list(nav["Accounting"]) == ["Ledger", "Exports"]


# ---------------------------------------------------------------------------
# The Overview's shape, language and reading order
# ---------------------------------------------------------------------------


def test_overview_is_five_calm_zones_in_operator_words(world):
    s, _, _, _ = world
    client = signed_in(s.admin)
    markup = main(get(client, OVERVIEW))
    snapshot = build_snapshot(Scope.parse({"mode": "test"}))

    # Six calm sections: the work, the open payouts, the money, and beside them
    # the reference search, the queues and what was just done.
    assert len(re.findall(r"<section", markup)) <= 6

    # Level-3 detail moved; it did not get a smaller font on the homepage.
    for banned in (
        "Checked against",
        "Lines that differ",
        "What each figure counts",
        "cannot prove",
        "by way of paying",
        "Provider-reported balance unavailable",
        "Transactions that do not balance",
    ):
        assert banned not in markup, banned
    # One table only, the open payouts by method. No reconciliation table.
    assert markup.count("<table") == 1 and "Where payouts stand" in markup

    # Three scope controls, not eleven.
    controls = re.findall(r"<(?:select|input)(?![^>]*type=\"hidden\")", markup)
    assert len(controls) <= 3, controls
    for gone in ("Payout rail", "Rail stage", "Settlement currency", "Payout state"):
        assert gone not in markup, gone

    # The dinar queue is one click away.
    assert (
        f'href="{DZD}?mode=test&amp;period=30d"><b>Dinar, by hand</b>' in markup
    )

    # The three amounts that are routinely confused, named as different things.
    for key, label in (
        ("gross_funded", "Paid by senders"),
        ("recognized_revenue", "Earned by Wassla"),
        ("traveler_outstanding", "Owed to travelers"),
    ):
        assert label in markup
        assert format_eur(snapshot["metrics"][key]["amount_eur_cents"]) in markup
    for jargon in ("Gross funded volume", "Recognised Wassla revenue", "Rail"):
        assert jargon not in markup, jargon

    # K3 does not claim a reconciliation verdict it did not compute. The
    # operational page makes the comprehensive audit an explicit destination.
    assert "Finance reconciled" not in markup
    assert "Check the books" in markup
    assert f'href="{RECONCILIATION}?mode=test&amp;period=30d"' in markup

    # Nothing to do is a stated sentence, not an absence and not empty cards.
    assert "No payout actions or failed refunds were found in this scope" in markup
    for queue in (
        "Payments to check",
        "Refunds to finish by hand",
        "Payout methods to approve",
    ):
        assert queue in markup
    assert 'class="work"' not in markup

    # Nothing on this page can move money.
    assert "<form" not in markup.replace('<form method="get"', "")
    for banned in ("Pay now", "Mark paid", "Reverse", "Refund now", "Retry"):
        assert banned not in markup, banned

    # At 375px the DOM order is the reading order, so it is the contract.
    assert (
        markup.index("Needs you")
        < markup.index("Dinar, by hand")
        < markup.index("Paid by senders")
    )

    # One snapshot per view. No timer, no fetch loop, no per-figure request.
    assert "setInterval" not in markup and "fetch(" not in markup


def test_a_raised_state_is_drawn_more_strongly_and_names_its_owner(world):
    s, payout, _, _ = world
    hold(payout, "h52-hold")
    markup = main(get(signed_in(s.admin), OVERVIEW))

    assert "Payouts that need Finance" in markup
    assert "Nothing needs Finance right now" not in markup
    # It is a row of the work list, not a paragraph among the paid history.
    work = markup[markup.index('class="work"') : markup.index("Where payouts stand")]
    assert "Payouts that need Finance" in work
    assert "Finance acts" in markup


# ---------------------------------------------------------------------------
# The payout operations hub
# ---------------------------------------------------------------------------


def test_payout_hub_groups_by_what_an_operator_asks_and_opens_the_real_screen(world):
    s, payout, _, _ = world
    client = signed_in(s.admin)

    markup = main(get(client, PAYOUTS))
    assert f'href="{DZD}?mode=test&amp;rail=manual_dzd"' in markup
    assert f'href="{PAYOUTS}?mode=test&amp;rail=manual_eur"' in markup
    assert f'href="{reverse("admin_console:payouts")}?mode=test"' in markup
    assert "All payouts register" in markup
    for label in ("Open", "Stopped", "Ready", "On the way", "Not due yet", "Paid"):
        assert f">{label}<span" in markup, label
    # Nobody should need H5's eleven-bucket taxonomy to find a payout.
    assert "Funded, not yet delivered" not in markup

    # The harness leaves its payout eligible, which is the `ready` cohort, and
    # a row opens the audited screen that owns it.
    ready = get(client, PAYOUTS, cohort="ready")
    assert ready.context["selected"] == "ready"
    assert reverse("admin_console:payout-detail", args=[payout.pk]) in main(ready)

    # `cohort` is this module's own key; H5 refuses a filter it does not know,
    # so it must never reach `Scope.parse`.
    assert get(client, PAYOUTS, cohort="attention").status_code == 200

    # And the hub opens on the open work, the stopped ones first.
    payout.status = Payout.Status.FAILED
    payout.save(update_fields=["status"])
    opened = get(client, PAYOUTS)
    assert opened.context["selected"] == "open"
    assert [group["key"] for group in opened.context["groups"]] == ["attention"]
    assert reverse("admin_console:payout-detail", args=[payout.pk]) in main(opened)


# ---------------------------------------------------------------------------
# The manual dinar queue
# ---------------------------------------------------------------------------


def test_dzd_queue_shows_four_cohorts_with_safe_rows_and_names_what_cannot_move(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="h52dzd")
    client = signed_in(s.admin)
    markup = main(get(client, DZD, cohort="waiting"))

    for label in ("To send", "Being sent", "Sent, not confirmed", "Paid"):
        assert f">{label}<span" in markup, label

    # The row carries what an operator needs and nothing they must not have.
    # Once: a stage holds one entry per rail and each lists only its own.
    assert markup.count(f">{str(payout.public_reference)[:8]}<") == 1
    assert tracking.for_deal(payout.deal) in markup
    assert payout.traveler.full_name or payout.traveler.email
    assert (payout.traveler.full_name or payout.traveler.email) in markup
    assert format_eur(payout.amount_eur_cents) in markup
    assert "DZD" in markup
    for field in SENSITIVE:
        assert not re.search(field, markup, re.I), field
    assert "<form" not in markup.replace('<form method="get"', "")

    # Blocked, held and disputed dinar payouts are in none of the four cohorts
    # and must not be quietly missing from the page either.
    hold(payout, "h52-stuck")
    assert "cannot move" in main(get(client, DZD))


# ---------------------------------------------------------------------------
# Refunds and disputes
# ---------------------------------------------------------------------------


def test_exceptions_page_names_the_owner_and_stays_calm_when_there_is_nothing(world):
    s, payout, _, _ = world
    client = signed_in(s.admin)

    calm = main(get(client, EXCEPTIONS))
    assert "Why they are stopped" in calm
    assert "Refunds" in calm
    # "Nothing to do" and "not checked" must never look the same, and a zero is
    # not an exception worth a card every morning.
    assert "No payout is held or disputed" in calm
    assert "st-exception" not in calm

    hold(payout, "h52-owner")
    raised = main(get(client, EXCEPTIONS))
    assert "Finance hold" in raised
    assert "Finance acts next" in raised
    # The stopped payout is listed, and its table is a list on a phone too.
    assert reverse("admin_console:payout-detail", args=[payout.pk]) in raised
    tables = re.findall(r"<table[^>]*>", raised)
    assert tables and all('class="stackable' in table for table in tables)


# ---------------------------------------------------------------------------
# The rows of the three payout lists
# ---------------------------------------------------------------------------


def summary_only():
    """A role of its own: it may read the Finance figures and open no payout."""

    from django.contrib.auth import get_user_model
    from django.contrib.auth.models import Group, Permission

    from apps.admin_panel.permissions import admin_permission

    user = get_user_model().objects.create_user(
        username="h52summary@example.com", email="h52summary@example.com", is_staff=True
    )
    group = Group.objects.create(name="h52-summary-only")
    app_label, codename = admin_permission("view_finance_summary").split(".")
    group.permissions.add(
        Permission.objects.get(content_type__app_label=app_label, codename=codename)
    )
    user.groups.add(group)
    client = Client()
    staff_login(client, user)
    return client


def test_names_and_titles_need_view_payouts(configured_h4):  # noqa: F811
    s, payout, _ = build_manual(prefix="h52names")
    name = payout.traveler.full_name or payout.traveler.email
    title = parcel_title(payout.deal.delivery_request)
    detail = reverse("admin_console:payout-detail", args=[payout.pk])
    finance, summary = signed_in(s.admin), summary_only()
    assert name and title

    def rows():
        for path, params in (
            (DZD, {}),
            (PAYOUTS, {"rail": "manual_dzd"}),
            (EXCEPTIONS, {}),
        ):
            yield path, params

    def check():
        for path, params in rows():
            seen = main(get(finance, path, **params))
            assert name in seen and title in seen and detail in seen, path
            hidden = body(get(summary, path, **params))
            assert f"TR-{payout.traveler_id}" in hidden, path
            assert tracking.for_deal(payout.deal) in hidden, path
            for private in (name, title, payout.traveler.email, detail):
                assert private not in hidden, (path, private)

    # On its way out it is in the first two lists; held, it is also on "Stopped".
    for path, params in list(rows())[:2]:
        assert detail in main(get(finance, path, **params)), path
    hold(payout, "h52-names")
    for path, params in ((PAYOUTS, {"rail": "manual_dzd"}), (EXCEPTIONS, {})):
        seen = main(get(finance, path, **params))
        assert name in seen and title in seen and detail in seen, path
        hidden = body(get(summary, path, **params))
        assert f"TR-{payout.traveler_id}" in hidden, path
        for private in (name, title, payout.traveler.email, detail):
            assert private not in hidden, (path, private)


def test_the_lists_do_not_query_once_per_row(configured_h4, monkeypatch):  # noqa: F811
    s, _, _ = build_manual(prefix="h52q1")
    client = signed_in(s.admin)
    pages = ((DZD, {}), (PAYOUTS, {"rail": "manual_dzd"}))

    def queries():
        counts = []
        for path, params in pages:
            with CaptureQueriesContext(connection) as captured:
                assert get(client, path, **params).status_code == 200
            counts.append(len(captured))
        return counts

    queries()  # The first render also fills Django's own caches.
    one = queries()
    build_manual(prefix="h52q2")
    assert len(get(client, DZD).context["groups"][0]["rows"]) == 2
    assert queries() == one

    # Past a list's length the heading still counts them all and links to every row.
    monkeypatch.setattr(ops, "LIST_LIMIT", 1)
    cut = get(client, DZD)
    group = cut.context["groups"][0]
    assert (group["count"], len(group["rows"]), group["more"]) == (2, 1, True)
    assert "Open every row behind this stage" in main(cut)


def test_by_stripe_keeps_to_stripe_and_counts_the_old_records_it_leaves_out(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="h52old")
    client = signed_in(s.admin)
    detail = reverse("admin_console:payout-detail", args=[payout.pk])

    # A payout paid by hand is not "By Stripe"; a link that asks for it says so.
    assert detail not in main(get(client, PAYOUTS))
    linked = main(get(client, PAYOUTS, rail="manual_dzd"))
    assert detail in linked and "paid by hand in dinars, not by Stripe" in linked
    assert "older payout" not in main(get(client, PAYOUTS))

    # An old record with no usable method is in no list: it is counted and linked.
    # Such a record has no frozen snapshot, which the database no longer lets a payout lose,
    # so its guard is lifted to stand one up.
    with connection.cursor() as cursor:
        cursor.execute("ALTER TABLE finance_payout DISABLE TRIGGER payout_snapshot_immutable")
        try:
            Payout.objects.filter(pk=payout.pk).update(snapshot_version=0, payout_currency="")
        finally:
            cursor.execute("ALTER TABLE finance_payout ENABLE TRIGGER payout_snapshot_immutable")
    page = get(client, PAYOUTS)
    assert page.context["unclassified"] == 1
    assert detail not in main(page)
    assert "1 older payout has no stored payout method" in main(page)
    assert "cohort=unclassified" in page.context["unclassified_url"]
    assert detail in main(get(client, PAYOUTS, cohort="unclassified"))

    # The server refuses to settle such a payout, so its page never offers it.
    Payout.objects.filter(pk=payout.pk).update(
        status=Payout.Status.ELIGIBLE, eligible_at=timezone.now()
    )
    old = get(client, detail)
    assert "This old payout was saved without payment details" in main(old)
    assert "Mark payout paid" not in main(old)
    for action in ("", "manual"):
        assert client.post(detail, {"action": action}).status_code == 403
    payout.refresh_from_db()
    assert payout.status == Payout.Status.ELIGIBLE


def test_the_next_block_names_the_first_thing_to_do_or_is_absent(
    configured_h4,  # noqa: F811
):
    s, payout, _ = build_manual(prefix="h52next")
    client = signed_in(s.admin)

    with override_settings(PAYOUT_DZD_EXECUTION_ENABLED=True):
        ready = get(client, DZD)
        assert ready.context["next"] and 'class="next"' in main(ready)
        # Not for another environment's money, nor for a role that cannot send.
        assert get(client, DZD, mode="live").context["next"] is None
        assert get(summary_only(), DZD).context["next"] is None
    assert get(client, PAYOUTS).context["next"] is None
    assert get(client, EXCEPTIONS).context["next"] is None

    hold(payout, "h52-next")
    with override_settings(PAYOUT_DZD_EXECUTION_ENABLED=True):
        assert get(client, DZD).context["next"] is None
    assert get(client, EXCEPTIONS).context["next"]


def test_finance_exception_links_respect_capabilities_and_environment():
    from django.contrib.auth import get_user_model
    from django.contrib.auth.models import Group, Permission

    from apps.admin_panel.permissions import admin_permission

    metrics = {key: {"count": 1} for key in (
        "held_payouts", "user_disputed_payouts", "provider_disputed_payouts"
    )}
    for capability in (
        None, "view_disputes", "view_payment_orders", "view_payment_attempts",
        "issue_refunds", "settle_manual_refunds",
    ):
        name = f"exception-links-{capability}"
        user = get_user_model().objects.create_user(
            username=name, email=f"{name}@example.com", is_staff=True
        )
        if capability:
            app_label, codename = admin_permission(capability).split(".")
            group = Group.objects.create(name=name)
            group.permissions.add(Permission.objects.get(
                content_type__app_label=app_label, codename=codename
            ))
            user.groups.add(group)
        result = ops.build_exceptions({"metrics": metrics}, {"mode": "live"}, None, user=user)
        assert bool(result["disputes_url"]) == (capability == "view_disputes")
        assert bool(result["blocks"][1]["url"]) == (capability == "view_disputes")
        assert bool(result["payments_url"]) == (capability in ("view_payment_orders", "view_payment_attempts"))
        assert bool(result["refunds_url"]) == (capability in ("issue_refunds", "settle_manual_refunds"))
        for url in (result["disputes_url"], result["payments_url"], result["refunds_url"],
                    *(row["url"] for row in result["blocks"])):
            if url:
                assert "mode=live" in url


def test_finance_payout_links_preserve_valid_environment_and_cohort():
    from django.test import RequestFactory

    from apps.admin_panel.console_manual_payout import _queue_return

    url = ops._payout_detail_url(123, {"mode": "live", "cohort": "waiting"}, manual=True)
    assert url.endswith("?mode=live&cohort=waiting")
    request = RequestFactory().get(url)
    assert _queue_return(request)["url"].endswith("?cohort=waiting&mode=live")
    invalid = RequestFactory().get("/", {"mode": "bad", "cohort": "bad"})
    assert "?" not in _queue_return(invalid)["url"]


def test_an_amount_h5_refuses_to_assert_is_words_and_never_zero(world, monkeypatch):
    s, _, _, _ = world
    real = ops.build_operational_snapshot

    def partial(scope, **kwargs):
        snapshot, queries = real(scope, **kwargs)
        snapshot["metrics"]["held_payouts"] = {
            "count": 3,
            "amount_eur_cents": None,
            "status": "partial",
        }
        return snapshot, queries

    monkeypatch.setattr(ops, "build_operational_snapshot", partial)
    markup = main(get(signed_in(s.admin), EXCEPTIONS))
    assert "Partial" in markup
    assert "<b data-unknown>Partial</b>" in markup


# ---------------------------------------------------------------------------
# Reconciliation: nothing was weakened by moving it
# ---------------------------------------------------------------------------


def test_reconciliation_keeps_every_comparison_and_a_mismatch_escalates(
    world, monkeypatch
):
    s, _, _, _ = world
    client = signed_in(s.admin)
    markup = main(get(client, RECONCILIATION))
    snapshot = build_snapshot(Scope.parse({"mode": "test"}))

    assert len(snapshot["integrity"]["comparisons"]) == 6
    for row in snapshot["integrity"]["comparisons"].values():
        assert format_eur(row["reported_eur_cents"]) in markup
        assert format_eur(row["authority_eur_cents"]) in markup
    assert "Lines that differ" in markup
    assert "Transactions that do not balance" in markup
    assert "What each figure counts" in markup
    assert "What this page cannot prove" in markup
    for limitation in snapshot["limitations"]:
        assert escape(limitation) in markup, limitation
    assert "The same debt, by way of paying and by provider" in markup

    real = ops.build_snapshot

    def broken(scope, **options):
        snap = real(scope, **options)
        snap["integrity"]["status"] = "mismatch"
        comparison = snap["integrity"]["comparisons"]["applied_funding"]
        comparison["difference_eur_cents"] = 1234
        comparison["row_mismatches"] = 2
        return snap

    monkeypatch.setattr(ops, "build_snapshot", broken)
    audit = main(get(client, RECONCILIATION))
    assert "Disagrees" in audit and format_eur(1234) in audit
    # The checks are closed while they agree, and never when one does not.
    assert '<details class="more" id="checks">' in markup
    assert '<details class="more" id="checks" open>' in audit

    # The narrow Overview does not publish a stale or uncomputed alarm. The
    # mismatch and its evidence remain explicit on Reconciliation.
    overview = main(get(client, OVERVIEW))
    assert "investigation required" not in overview
    assert "Lines that differ" not in overview
    assert "Check the books" in overview


def test_accounting_opens_on_what_moved_and_what_is_owed(world):
    s, _, _, _ = world
    markup = main(get(signed_in(s.admin), RECONCILIATION, period="7d"))
    metrics = build_snapshot(Scope.parse({"mode": "test", "period": "7d"}))["metrics"]
    summary, detail = markup.split('id="more"')

    moved, now = summary.split('id="now"')
    for part, figures in ((moved, ops.BOOKS_PERIOD), (now, ops.BOOKS_NOW)):
        for key, _picture, label, _says in figures:
            row = re.search(
                rf'<a href="([^"]*metric={key})">(.*?)</a>', part, re.S
            )
            assert row, key
            assert "mode=test" in row[1] and "period=7d" in row[1]
            assert label in row[2]
            assert format_eur(metrics[key]["amount_eur_cents"]) in row[2]
    # Only the states that hold money are listed.
    for bucket, label in words.LIABILITY_LABELS.items():
        listed = f"<b>{label}</b>" in now
        assert listed == bool(metrics[f"liability_{bucket}"]["count"]), bucket
    assert "Lines that differ" in detail and "Lines that differ" not in summary


def test_reconciliation_speaks_plainly_and_keeps_the_servers_own_sentences(world):
    s, _, _, _ = world
    markup = main(get(signed_in(s.admin), RECONCILIATION))
    shown, recorded = markup.split("How this page is made")
    text = re.sub(r"<[^>]+>", " ", shown)
    jargon = r"\b(cohort|canonical|H0|rails?|semantics|provenance)\b"
    assert not re.search(jargon, text, re.I), re.search(jargon, text, re.I)
    for limitation in build_snapshot(Scope.parse({"mode": "test"}))["limitations"]:
        assert escape(words.PLAIN[limitation]) in shown
        assert escape(limitation) in recorded


# ---------------------------------------------------------------------------
# Contracts that hold for every destination
# ---------------------------------------------------------------------------


def test_no_destination_leaks_a_sensitive_field_or_explodes_into_tables(
    configured_h4,  # noqa: F811
):
    s, _, _ = build_manual(prefix="h52leak")
    client = signed_in(s.admin)

    for path in PAGES:
        text = body(get(client, path))
        for field in SENSITIVE:
            assert not re.search(field, text, re.I), f"{field} in {path}"

    # Wide tables are the audit surface's answer, never a queue's. The Overview has
    # one small table of counts.
    assert "<table" not in main(get(client, EXCEPTIONS))
    assert main(get(client, OVERVIEW)).count("<table") == 1
    # A queue is a list: its table lays each row out as a block on a phone.
    for path in (PAYOUTS, DZD):
        for table in re.findall(r"<table[^>]*>", main(get(client, path))):
            assert 'class="stackable' in table, path
    assert "<table" in main(get(client, RECONCILIATION))

    # A bad filter is answered, not raised, and leaves no stale figure behind.
    with override_settings(**ENABLED):
        response = client.get(OVERVIEW, {"mode": "test", "period": "decade"})
    assert response.status_code == 400
    assert "could not be used" in body(response)


def test_recent_activity_lists_manual_payout_actions(configured_h4):  # noqa: F811
    from apps.finance.tests.test_manual_cancel import _cancel, _drive

    s, payout, _ = build_manual(prefix="h52-activity")
    payout = _drive(payout, s.admin, "paid")
    _cancel(payout, s.admin, expected_version=payout.state_version)

    labels = [row["title"] for row in ops._activity(20, mode="test")]
    for expected in (
        "Payout claimed",
        "Transfer started",
        "Marked as sent",
        "Marked as paid",
        "Transfer cancelled",
    ):
        assert expected in labels, (expected, labels)

