"""Phase J6.4 — the Person profile as the operational page for a user.

Four things are pinned here.

* **It is complete.** From one page an operator reaches a person's identity,
  requests, journeys, offers, Deals, payments, payout setup and payouts,
  disputes, revealed ratings, notifications and audit history — through real
  records produced by the real services, not hand-made rows.
* **It is bounded.** One tab loads at a time, every history list pages, and the
  query count of the Overview and of each history tab does not grow with the
  history. A wall clock measures the machine; a query count measures the code.
* **It is role-scoped.** Reaching the page needs a capability that already
  shows the person's name; every tab below the header needs the capability
  that owns its data. Support never sees payment, payout or phone data.
* **It exposes nothing new.** No payout account value (masked or not), no
  hidden rating and no notification payload appears on any tab.
"""

from datetime import timedelta
from decimal import Decimal
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit

import pytest
from django.db import connection
from django.test import Client, override_settings
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone

from apps.admin_panel.permissions import assign_admin_roles
from apps.admin_panel.services import record_admin_action
from apps.deals.tests.phase4_factories import delivered_scenario, freeze_at
from apps.disputes.services import open_dispute
from apps.finance.tests.factories import make_user
from apps.notifications.models import Notification
from apps.parcels.models import DeliveryRequest, ParcelRequest
from apps.problems.models import ShipmentProblem
from apps.ratings.models import Rating
from apps.ratings.services import submit_rating
from apps.trips.models import Journey, JourneyLeg
from apps.admin_panel.tests.two_step_helpers import staff_login


pytestmark = pytest.mark.usefixtures("simulated_stripe")

TABS = (
    "overview", "identity", "activity", "deliveries", "payments", "payouts", "trust", "discovery", "audit"
)


@pytest.fixture(autouse=True)
def console_staticfiles(settings):
    """CI does not run collectstatic, so the hashed manifest does not exist.

    Every test here renders a console page, and the admin's own stylesheet is
    resolved through `{% static %}`; without this the manifest storage raises
    before any assertion about the page can run.
    """

    with override_settings(
        STORAGES={
            **settings.STORAGES,
            "staticfiles": {
                "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"
            },
        }
    ):
        yield


def staff(email, role):
    user = make_user(email, is_staff=True)
    assign_admin_roles(user, [role])
    return user


def client_for(user):
    client = Client()
    staff_login(client, user)
    return client


def profile_url(user, **params):
    url = reverse("admin_console:user-detail", args=(user.pk,))
    if params:
        url += "?" + "&".join(f"{key}={value}" for key, value in params.items())
    return url


@pytest.mark.django_db
def test_directory_return_and_ban_obligations(world):
    client = client_for(staff("j64-directory-owner@example.com", "super_admin"))
    directory = client.get(reverse("admin_console:users"), {
        "q": world.traveler.email, "status": "active", "page": "1",
    })
    row = directory.context["page_obj"].object_list[0]
    assert row.pk == world.traveler.pk
    url = profile_url(world.traveler, **{
        "from": "users", "uq": world.traveler.email, "us": "active", "up": "1",
        "next": "https://example.org",
    })
    page = client.get(url)
    expected = {"q": [world.traveler.email], "status": ["active"], "page": ["1"]}
    back = urlsplit(page.context["directory_url"])
    assert back.path == reverse("admin_console:users") and parse_qs(back.query) == expected
    for tab in page.context["tabs"]:
        params = parse_qs(urlsplit(tab["url"]).query)
        assert params["uq"] == [world.traveler.email]
        assert params["us"] == ["active"] and params["up"] == ["1"]
        assert "next" not in params
    forged = client.get(profile_url(world.traveler, **{"from": "https://example.org"}))
    assert not forged.context["directory_url"]
    action = next(a for a in page.context["header"]["actions"] if a["label"] == "Ban account")
    ban = client.get(action["url"])
    assert ban.status_code == 200
    assert "an open dispute" in ban.context["ask"]["note"]
    assert "https://example.org" not in ban.context["ask"]["cancel_url"]


@pytest.mark.django_db
def test_profile_return_context_and_deletion_follow_permissions(world):
    from apps.accounts.models import AccountDeletionRequest

    record = AccountDeletionRequest.objects.create(user=world.traveler)
    for role, allowed in (("ops", False), ("finance", False), ("support", True)):
        client = client_for(staff(f"j64-crumb-{role}@example.com", role))
        page = client.get(profile_url(world.traveler, **{"from": "users"}))
        assert page.status_code == 200
        assert bool(page.context["body"]["deletion"]) is allowed
        assert (record.reference in page.content.decode()) is allowed
        assert bool(page.context["header"]["back"]) is allowed
        assert page.context["directory_url"] == (reverse("admin_console:users") if allowed else "")
    ops = client_for(staff("j64-crumb-forged@example.com", "ops"))
    forged = ops.get(profile_url(world.traveler, **{"from": "payout-reviews"}))
    assert forged.context["header"]["back"] is None
    delivery = ops.get(profile_url(world.traveler, **{"from": "deals"}))
    assert delivery.context["header"]["back"]["label"] == "Deliveries"

    from apps.admin_panel.people_links import return_link

    for held, there in (("view_finance_summary", False), ("view_payouts", True)):
        with patch(
            "apps.admin_panel.console_menu.has_admin_permission",
            side_effect=lambda _, cap: cap == held,
        ):
            back = return_link("payouts", world.admin)
        assert (back is not None) is there
        assert back is None or back["url"] == reverse("admin_console:payouts")


@pytest.fixture
def world(client):
    """A delivered Deal with both ratings, an open dispute and an audit trail."""

    scenario = delivered_scenario(client, prefix="j64p")
    deal = scenario.deal
    with freeze_at(deal.rating_window_ends_at - timedelta(minutes=5)):
        submit_rating(deal_id=deal.pk, actor_id=scenario.sender.pk, score=5)
        submit_rating(deal_id=deal.pk, actor_id=scenario.traveler.pk, score=4)
    open_dispute(
        deal_id=deal.pk,
        actor_id=scenario.sender.pk,
        category="damaged",
        reason_text="Corner crushed on arrival.",
    )
    record_admin_action(
        actor=scenario.admin,
        action="admin.access_disabled",
        target=scenario.traveler,
        reason="QA synthetic audit entry",
    )
    return scenario


# ---------------------------------------------------------------------------
# Completeness, through a Super Admin
# ---------------------------------------------------------------------------


@pytest.mark.django_db
def test_a_super_admin_sees_the_whole_person_from_one_page(world):
    owner = staff("j64-owner@example.com", "super_admin")
    client = client_for(owner)
    traveler, sender, deal = world.traveler, world.sender, world.deal

    page = client.get(profile_url(traveler))
    assert page.status_code == 200
    body = page.content.decode()
    header = page.context["header"]
    assert header["email"] == traveler.email
    assert f"Account #{traveler.pk}" in body
    assert "ID approved" in body
    assert [tab["key"] for tab in page.context["tabs"]] == list(TABS)

    overview = page.context["body"]
    facts = {fact["label"]: fact for fact in overview["facts"]}
    assert facts["Trips"]["detail"] == "1 in total"
    assert facts["Disputes"]["value"] == 1
    assert facts["Rating received"]["value"] == "5.0"
    assert overview["deals"]["traveler"] == 1 and overview["deals"]["sender"] == 0
    assert "Traveler" in overview["uses"]
    assert any("open dispute" in item["label"] for item in overview["attention"])

    def tab(user, name, **params):
        response = client.get(profile_url(user, tab=name, **params))
        assert response.status_code == 200, name
        return response

    identity = tab(traveler, "identity").context["body"]
    assert identity["kyc_list"]["rows"], "KYC submissions are listed"

    requests = tab(sender, "activity", view="requests")
    # Parcels are named by their tracking number (L11A), not a record id.
    assert world.delivery_request.tracking_number in requests.content.decode()
    journeys = tab(traveler, "activity", view="journeys")
    assert f"Trip {world.base.journey.pk}" in journeys.content.decode()
    offers = tab(sender, "activity", view="offers")
    offer_row = offers.context["body"]["list"]["rows"][0]
    labels = [cell["label"] for cell in offer_row["cells"]]
    assert labels[-3:-1] == ["Boost", "Traveler total"]
    assert offer_row["cells"][labels.index("Traveler total")]["primary"] != "—"

    # Amounts are for staff with finance rights; support reads the rest.
    support = client_for(staff("j64-amounts-support@example.com", "support"))
    for view, columns in (
        ("requests", {"Reward"}), ("offers", {"Base reward", "Boost", "Traveler total"}),
    ):
        url = profile_url(sender, tab="activity", view=view)
        for viewer, shown in ((client, columns), (support, set())):
            page = viewer.get(url)
            assert page.context["body"]["list"]["rows"]
            table = page.context["body"]["list"]["table"]
            assert columns & {column["label"] for column in table["columns"]} == shown
            body = page.content.decode()
            assert ("€" in body) is bool(shown), view
            assert "boost" not in body.lower() or shown, view

    deliveries = tab(sender, "deliveries").content.decode()
    assert deal.delivery_request.tracking_number in deliveries
    # The counterparty is a link to their own profile.
    assert reverse("admin_console:user-detail", args=(traveler.pk,)) in deliveries
    sending = tab(sender, "deliveries", role="sending", state="completed").context["body"]
    carrying = tab(sender, "deliveries", role="carrying").context["body"]
    assert sending["segments"][0]["url"].endswith("role=sending")
    assert not carrying["list"]["rows"]
    payout = deal.payout
    # The Money column never shows the Sender the Traveler's payout.
    with patch("apps.admin_panel.console_people.default_mode", return_value=payout.provider_mode):
        sent = tab(sender, "deliveries", role="sending", state="completed").context["body"]
    for row in sent["list"]["rows"]:
        money = row["cells"][4]
        assert money["label"] == "Money" and not money["secondary"]
        assert not money["primary"].startswith(("TEST", "LIVE"))
    with patch("apps.admin_panel.console_people.default_mode", return_value=payout.provider_mode):
        rows = tab(traveler, "deliveries", role="carrying").context["body"]["list"]["rows"]
        assert rows[0]["cells"][4]["primary"].startswith(payout.provider_mode.upper())
    other_mode = "live" if payout.provider_mode == "test" else "test"
    with patch("apps.admin_panel.console_people.default_mode", return_value=other_mode):
        rows = tab(traveler, "deliveries", role="carrying").context["body"]["list"]["rows"]
        assert not rows[0]["cells"][4]["primary"].startswith(("TEST", "LIVE"))

    payments = tab(sender, "payments").context["body"]["list"]["rows"]
    assert any(row["cells"][0]["primary"] == "Delivery payment" for row in payments)
    tab(traveler, "payouts")

    disputes = tab(traveler, "trust", view="disputes").context["body"]["list"]["rows"]
    assert len(disputes) == 1
    ratings = tab(traveler, "trust", view="ratings").context["body"]["list"]["rows"]
    assert {row["cells"][0]["secondary"] for row in ratings} == {"Received", "Given"}
    tab(traveler, "trust", view="notifications")

    audit = tab(traveler, "audit").context["body"]["list"]["rows"]
    assert any(row["cells"][1]["primary"] == "Admin access disabled" for row in audit)

    # An unknown tab is the Overview, never an error.
    assert client.get(profile_url(traveler, tab="chat")).context["tab"] == "overview"


# ---------------------------------------------------------------------------
# Roles
# ---------------------------------------------------------------------------


@pytest.mark.django_db
def test_every_role_sees_only_the_tabs_its_capabilities_own(world):
    traveler = world.traveler
    traveler.phone = "+213555123456"
    traveler.save(update_fields=["phone"])

    expected = {
        "support": {"overview", "identity", "activity", "deliveries", "trust", "discovery", "audit"},
        "ops": {"overview", "activity", "deliveries", "trust", "audit"},
        # Finance and Trust hold `view_deals`, so Activity shows them the offers
        # behind a Deal; requests and journeys stay Ops/Support views.
        "finance": {"overview", "identity", "activity", "deliveries", "payments", "payouts", "trust", "audit"},
        "trust_verification": {
            "overview", "identity", "activity", "deliveries", "trust", "discovery", "audit"
        },
    }
    for role, tabs in expected.items():
        client = client_for(staff(f"j64-{role}@example.com", role))
        page = client.get(profile_url(traveler))
        assert page.status_code == 200, role
        assert {tab["key"] for tab in page.context["tabs"]} == tabs, role
        # A tab outside the role is not rendered even when asked for by URL.
        for hidden in set(TABS) - tabs:
            assert client.get(profile_url(traveler, tab=hidden)).context["tab"] == "overview"
        body = page.content.decode()
        if role != "trust_verification":
            assert traveler.phone not in body, role

    # Trust holds `view_user_sensitive`, so the phone is theirs to see.
    trust = client_for(staff("j64-trust2@example.com", "trust_verification"))
    assert traveler.phone in trust.get(profile_url(traveler)).content.decode()

    # Support can read the person but never the money.
    support = client_for(staff("j64-support2@example.com", "support"))
    overview = support.get(profile_url(traveler)).context["body"]
    assert overview["payout"] is None and overview["issues"] is None
    deliveries = support.get(profile_url(traveler, tab="deliveries")).context["body"]["list"]["rows"]
    assert deliveries
    money = deliveries[0]["cells"][4:6]
    assert [cell["label"] for cell in money] == ["Money", "Amount"]
    assert all(cell["primary"] == "—" and not cell["secondary"] for cell in money)

    # A signed-in non-staff user is not an operator.
    assert client_for(world.sender).get(profile_url(traveler)).status_code == 302


@pytest.mark.django_db
def test_no_payout_value_hidden_rating_or_notification_payload_reaches_the_page(world):
    from apps.finance.tests.test_phase_j12_finance_route_performance import (
        SECRET_CCP,
        SECRET_RIP,
    )

    traveler = world.traveler
    Notification.objects.create(
        recipient=traveler,
        channel="deal.funded",
        event_id="j64-private-payload",
        payload={"deal_id": world.deal.pk, "note": "PRIVATE-PAYLOAD-SENTINEL"},
    )
    owner = client_for(staff("j64-owner2@example.com", "super_admin"))
    pages = [owner.get(profile_url(traveler, tab=name)).content.decode() for name in TABS]
    pages.append(owner.get(profile_url(traveler, tab="trust", view="notifications")).content.decode())
    flat = "\n".join(pages)
    for forbidden in ("PRIVATE-PAYLOAD-SENTINEL", SECRET_CCP, SECRET_RIP, "••••"):
        assert forbidden not in flat
    assert "Deal funded" in flat


@pytest.mark.django_db
def test_ratings_inside_the_blind_window_stay_hidden(client):
    scenario = delivered_scenario(client, prefix="j64blind")
    with freeze_at(scenario.deal.rating_window_ends_at - timedelta(hours=1)):
        submit_rating(deal_id=scenario.deal.pk, actor_id=scenario.sender.pk, score=2)
    owner = client_for(staff("j64-owner3@example.com", "super_admin"))
    page = owner.get(profile_url(scenario.traveler, tab="trust", view="ratings"))
    listing = page.context["body"]["list"]
    assert listing["rows"] == []
    assert "1 rating is still inside the blind review window" in listing["note"]
    overview = owner.get(profile_url(scenario.traveler)).context["body"]
    assert next(f for f in overview["facts"] if f["label"] == "Rating received")["value"] == "New"
    assert Rating.objects.filter(ratee=scenario.traveler).count() == 1


@pytest.mark.django_db
def test_a_problem_waiting_for_staff_is_shown_only_to_those_who_read_cases(world):
    ShipmentProblem.objects.create(
        deal=world.deal, reported_by=world.sender, reporter_role="sender",
        kind=ShipmentProblem.Kind.PARCEL_DAMAGED,
        status=ShipmentProblem.Status.ESCALATED, escalated_at=timezone.now(),
    )
    support = client_for(staff("j64-problem@example.com", "support"))
    attention = support.get(profile_url(world.traveler)).context["body"]["attention"]
    assert any(row["label"] == "1 problem waiting for staff" for row in attention)
    cases = support.get(profile_url(world.traveler, tab="trust")).context["body"]["sections"][0]["rows"]
    assert any(row["label"] == "Problem: parcel damaged" for row in cases)

    # Trust holds `view_disputes` too; a role without it is told nothing.
    with patch(
        "apps.admin_panel.console_people.has_admin_permission",
        side_effect=lambda _, cap: cap != "view_disputes",
    ):
        page = support.get(profile_url(world.traveler))
    assert not any("problem" in row["label"] for row in page.context["body"]["attention"])


# ---------------------------------------------------------------------------
# Cost
# ---------------------------------------------------------------------------


def _grow_history(scenario, count):
    """Cheap, valid history rows for the lists whose growth is measured."""

    base = scenario.delivery_request
    for index in range(count):
        DeliveryRequest.objects.create(
            sender=scenario.sender,
            kind=ParcelRequest.Kind.DELIVERY,
            status=ParcelRequest.Status.OPEN,
            pickup_location=base.pickup_location,
            pickup_place=base.pickup_location.canonical_place,
            delivery_location=base.delivery_location,
            delivery_place=base.delivery_location.canonical_place,
            ready_window_start=base.ready_window_start,
            ready_window_end=base.ready_window_end,
            deadline_at=base.deadline_at,
            actual_weight_kg=Decimal("1.00"),
            declared_value_eur_cents=5_000,
            traveler_reward_eur_cents=1_500,
            title=f"Growth parcel {index}",
            description="Synthetic growth parcel",
            description_is_accurate=True,
            item_is_legal=True,
            no_prohibited_goods=True,
            declared_value_is_accurate=True,
            customs_responsibilities_understood=True,
            category=ParcelRequest.ItemType.DOCUMENTS,
            item_type=ParcelRequest.ItemType.DOCUMENTS,
        )
        journey = Journey.objects.create(
            traveler=scenario.traveler,
            start_location=scenario.base.journey.start_location,
            start_place=scenario.base.journey.start_location.canonical_place,
            destination_location=scenario.base.journey.destination_location,
            destination_place=scenario.base.journey.destination_location.canonical_place,
            status=Journey.Status.ACTIVE,
            published_at=timezone.now(),
        )
        leg = scenario.base.leg
        JourneyLeg.objects.create(
            journey=journey,
            position=0,
            mode=leg.mode,
            origin=leg.origin,
            origin_place=leg.origin.canonical_place,
            destination=leg.destination,
            destination_place=leg.destination.canonical_place,
            depart_at=leg.depart_at + timedelta(days=index + 1),
            arrive_at=leg.arrive_at + timedelta(days=index + 1),
            capacity_kg=leg.capacity_kg,
            distance_meters=leg.distance_meters,
        )
        Notification.objects.create(
            recipient=scenario.traveler,
            channel="deal.updated",
            event_id=f"j64-growth-{scenario.traveler.pk}-{index}-{count}",
            payload={"deal_id": scenario.deal.pk},
        )
        record_admin_action(
            actor=scenario.admin, action="admin.access_enabled", target=scenario.traveler
        )


MEASURED = (
    ("traveler", {}),
    ("sender", {}),
    ("sender", {"tab": "activity", "view": "requests"}),
    ("traveler", {"tab": "activity", "view": "journeys"}),
    ("sender", {"tab": "activity", "view": "offers"}),
    ("sender", {"tab": "deliveries"}),
    ("sender", {"tab": "payments"}),
    ("traveler", {"tab": "payouts"}),
    ("traveler", {"tab": "identity"}),
    ("traveler", {"tab": "trust", "view": "disputes"}),
    ("traveler", {"tab": "trust", "view": "ratings"}),
    ("traveler", {"tab": "trust", "view": "notifications"}),
    ("traveler", {"tab": "audit"}),
)


def _measure(client, world):
    counts = {}
    for who, params in MEASURED:
        url = profile_url(getattr(world, who), **params)
        client.get(url)  # warm the session and permission caches
        with CaptureQueriesContext(connection) as captured:
            assert client.get(url).status_code == 200
        counts[(who, tuple(sorted(params.items())))] = len(captured.captured_queries)
    return counts


@pytest.mark.django_db
def test_overview_and_every_history_tab_cost_the_same_as_history_grows(world):
    """Flat, and bounded. Twenty-five more requests, journeys, notifications
    and audit rows must not add a single query to any tab, and a page holds a
    page."""

    owner = client_for(staff("j64-owner4@example.com", "super_admin"))
    _grow_history(world, 2)
    small = _measure(owner, world)
    _grow_history(world, 25)
    large = _measure(owner, world)
    assert large == small, {key: (small[key], large[key]) for key in small if small[key] != large[key]}
    # A generous regression ceiling, not a target: the Finance dashboard beside
    # this page costs ~90 queries for one snapshot, and no profile tab may
    # become that.
    assert max(small.values()) <= 40, small

    requests = owner.get(profile_url(world.sender, tab="activity", view="requests"))
    listing = requests.context["body"]["list"]
    assert listing["page_obj"].paginator.count == 28
    assert len(listing["rows"]) == 20
    second = owner.get(profile_url(world.sender, tab="activity", view="requests", page=2))
    assert len(second.context["body"]["list"]["rows"]) == 8
