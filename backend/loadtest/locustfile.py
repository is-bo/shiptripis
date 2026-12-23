"""Wassla traffic mix for Locust, shaped on the Flutter screens.

Every task is one screen (or one app event) and issues exactly the requests
that screen issues, with the app's query parameters (``mobile/lib/data/
repositories.dart``, ``discovery_repository.dart`` and the providers in
``mobile/lib/app``):

* Session: cold start or resume. ``/api/me``, then Home's lists side by side:
  own requests, own Journeys, current deals, offers, chat threads, the bell's
  count, open trip questions, route alerts and both "some fit you" hints. List
  reads go through ``getAllPages``, which always sends ``page_size=100``.
* Browse trips, requests and people (20 rows), and a person's page.
* Deal detail, chat thread (``latest=1``), chat send, notification inbox
  (``bucket=active``), Deliveries history (20-row pages), Profile.
* Senders: request detail, Find Travelers (``limit=10&sort=best_match``), the
  place picker while creating a request.
* Travelers: Journey detail (the Journey, its progress and
  ``compatible-requests``), Earnings, the place picker while creating a Journey.
* Operators (2 %, or ``--operators N``): the server-rendered console.

Populations: senders 60 %, travelers 38 %, operators 2 %. A person looks at a
screen for 10 to 30 seconds (``--think-min``/``--think-max``), and their app
drops its connection after 15 idle seconds (``--idle-seconds``), as Dart's
HttpClient does. Per-user endpoint throttles stay at production values; task
weights keep one user inside them, so a 429 here is a real error. Relative
screen frequencies are an assumption (there is no production analytics yet).

Seed first (``seed.py``), then for example::

    locust -f backend/loadtest/locustfile.py --host http://127.0.0.1:8080 \
        --headless -u 1000 -r 20 -t 5m --csv .data/run-1000

The realtime connections every open app holds are ``tools/cmd/wsprobe``'s.
``LOADTEST_WORLD`` overrides the world file path.
"""

from __future__ import annotations

import itertools
import json
import os
import random
import time
import uuid
from pathlib import Path

import gevent
from locust import FastHttpUser, events, task

WORLD_PATH = Path(
    os.environ.get("LOADTEST_WORLD", Path(__file__).resolve().parent / ".data" / "world.json")
)
WORLD = json.loads(WORLD_PATH.read_text(encoding="utf-8"))
PLACE_QUERIES = WORLD["place_queries"]
PLACE_COUNTRIES = WORLD["place_countries"]
SAMPLE_DEALS = WORLD["sample_deal_ids"]

# Hand each simulated user a distinct seeded account, round-robin.
_SENDERS = itertools.cycle(WORLD["senders"])
_TRAVELERS = itertools.cycle(WORLD["travelers"])
_ADMINS = itertools.cycle(WORLD["admins"])

CHAT_LINES = (
    "On my way to the pickup point.",
    "Can we meet at 18:00?",
    "Parcel received, thank you.",
    "Boarding now.",
)


@events.init_command_line_parser.add_listener
def _(parser):  # noqa: ANN001
    parser.add_argument(
        "--chat-send-share",
        type=float,
        default=1.0,
        help="Multiplier on the chat-send task weight (0 disables writes).",
    )
    parser.add_argument("--think-min", type=float, default=10)
    parser.add_argument("--think-max", type=float, default=30)
    parser.add_argument("--idle-seconds", type=float, default=15)
    parser.add_argument("--operators", type=int, default=0, help="Exactly this many; 0 keeps 2 %%.")


@events.init.add_listener
def _(environment, **_kwargs):  # noqa: ANN001
    if environment.parsed_options and environment.parsed_options.operators:
        OperatorUser.fixed_count = environment.parsed_options.operators


class _AppUser(FastHttpUser):
    abstract = True
    account: dict

    def wait_time(self) -> float:
        options = self.environment.parsed_options
        return random.uniform(options.think_min, options.think_max)

    def on_start(self) -> None:
        self.headers = {
            "Authorization": f"Bearer {self.account['token']}",
            "Accept": "application/json",
            "Accept-Encoding": "gzip",
            "User-Agent": "shiptrip-loadtest/1",
        }
        self.catalogue_etags: dict[str, str] = {}
        self.last_read = time.monotonic()
        self.session()

    def _get(self, *reads: tuple[str, str]) -> None:
        """One screen: its reads leave together, as the app's do."""
        if time.monotonic() - self.last_read > self.environment.parsed_options.idle_seconds:
            self.client.client.clientpool.close()
        gevent.joinall(
            [
                gevent.spawn(self.client.get, path, name=name, headers=self.headers)
                for path, name in reads
            ]
        )
        self.last_read = time.monotonic()

    # -- shared screens ---------------------------------------------------

    @task(4)
    def session(self) -> None:
        self._get(("/api/me", "me"))
        self._get(
            ("/api/parcels?page_size=100", "parcels list"),
            ("/api/journeys?page_size=100", "journeys list"),
            ("/api/deals?scope=current&page_size=100", "deals ?scope=current"),
            ("/api/matches?page_size=100", "matches list (Offers)"),
            ("/api/chat/threads", "chat threads"),
            ("/api/notifications/unread-count", "notifications unread-count"),
            ("/api/journeys/progress/pending", "progress pending"),
            ("/api/discovery/alerts", "discovery alerts"),
            ("/api/discovery/profile/me", "discovery profile/me"),
            ("/api/discovery/matches?role=sender", "home hints (sender)"),
            ("/api/discovery/matches?role=traveler", "home hints (traveler)"),
        )

    @task(6)
    def deal_detail(self) -> None:
        # Home and Deliveries rows open the Deal. Without a Deal, the row the
        # user taps is their own request or Journey.
        if self.account.get("deal_ids"):
            deal_id = random.choice(self.account["deal_ids"])
            self._get(
                (f"/api/deals/{deal_id}", "deals detail"),
                (f"/api/deals/{deal_id}/schedule-change", "deals schedule-change"),
            )
        else:
            self.own_detail()

    @task(2)
    def live_event(self) -> None:
        # An offer or a delivery moved: the lists it names are read again.
        self._get(
            ("/api/matches?page_size=100", "matches list (Offers)"),
            ("/api/deals?scope=current&page_size=100", "deals ?scope=current"),
        )

    @task(5)
    def browse(self) -> None:
        self._get(
            random.choice(
                (
                    ("/api/discovery/trips?limit=20", "browse trips"),
                    ("/api/discovery/trips?limit=20&offset=20", "browse trips"),
                    ("/api/discovery/requests?limit=20", "browse requests"),
                    ("/api/discovery/people?role=sender&limit=20", "browse people"),
                )
            )
        )

    @task(2)
    def chat_inbox(self) -> None:
        self._get(("/api/chat/threads", "chat threads"))

    @task(6)
    def chat_thread(self) -> None:
        matches = self.account.get("chat_match_ids")
        if not matches:
            self.chat_inbox()
            return
        self._get(
            (
                f"/api/matches/{random.choice(matches)}/chat/messages?page_size=50&latest=1",
                "chat messages",
            )
        )

    @task(1)
    def chat_send(self) -> None:
        matches = self.account.get("chat_match_ids")
        if not matches or random.random() > self.environment.parsed_options.chat_send_share:
            return
        self.client.post(
            f"/api/matches/{random.choice(matches)}/chat/messages",
            json={"body": random.choice(CHAT_LINES), "client_message_id": str(uuid.uuid4())},
            headers=self.headers,
            name="chat send",
        )

    @task(3)
    def bell(self) -> None:
        # The badge count is already held by the header; the inbox reads the
        # active page, and sometimes the user opens the history tab too.
        self._get(("/api/notifications?bucket=active", "notifications list"))
        if random.random() < 0.25:
            self._get(("/api/notifications?bucket=history", "notifications list"))

    @task(1)
    def history(self) -> None:
        self._get(("/api/deals?scope=history&page_size=20", "deals ?scope=history"))

    @task(1)
    def profile(self) -> None:
        self._get(
            ("/api/deals?status=completed", "deals count (Profile)"),
            ("/api/users/me/ratings/summary", "ratings summary"),
        )

    def own_detail(self) -> None:
        raise NotImplementedError

    def place_search(self) -> None:
        # The Flutter place picker's exact query shape.
        query = random.choice(PLACE_QUERIES)
        country = random.choice(PLACE_COUNTRIES)
        self._get(
            (
                f"/api/geography/places?country={country}&q={query}"
                "&place_type=locality,airport&page_size=25",
                "geography places ?q",
            )
        )


class SenderUser(_AppUser):
    weight = 60

    def on_start(self) -> None:
        self.account = next(_SENDERS)
        super().on_start()

    def own_detail(self) -> None:
        request_id = random.choice(self.account["request_ids"])
        self._get((f"/api/parcels/{request_id}", "parcels detail"))

    @task(2)
    def request_detail(self) -> None:
        self.own_detail()

    @task(3)
    def find_travelers(self) -> None:
        pool = self.account["open_request_ids"] or self.account["request_ids"]
        self._get(
            (
                f"/api/matches/find-travelers?parcel_id={random.choice(pool)}"
                "&limit=10&offset=0&sort=best_match",
                "matches find-travelers",
            )
        )

    @task(2)
    def create_request(self) -> None:
        self.place_search()

    @task(1)
    def reference(self) -> None:
        # The country catalogue carries a strong ETag; a warm client revalidates.
        path = "/api/geography/countries"
        headers = dict(self.headers)
        if etag := self.catalogue_etags.get(path):
            headers["If-None-Match"] = etag
        with self.client.get(
            path, name="geography countries", headers=headers, catch_response=True
        ) as r:
            if r.status_code == 304:
                r.success()
            elif r.status_code == 200 and r.headers.get("ETag"):
                self.catalogue_etags[path] = r.headers["ETag"]


class TravelerUser(_AppUser):
    weight = 38

    def on_start(self) -> None:
        self.account = next(_TRAVELERS)
        super().on_start()

    def own_detail(self) -> None:
        journey_id = random.choice(self.account["journey_ids"])
        self._get(
            (f"/api/journeys/{journey_id}", "journeys detail"),
            (f"/api/journeys/{journey_id}/progress", "journeys progress"),
        )

    @task(4)
    def journey_detail(self) -> None:
        # The Journey screen reads the Journey and its compatible requests.
        self.own_detail()
        journey_id = random.choice(self.account["journey_ids"])
        self._get(
            (
                f"/api/matches/compatible-requests?journey_id={journey_id}",
                "matches compatible-requests",
            )
        )

    @task(1)
    def earnings(self) -> None:
        self._get(("/api/payouts?page=1&page_size=30", "payouts (Earnings)"))

    @task(1)
    def create_journey(self) -> None:
        self.place_search()


class OperatorUser(FastHttpUser):
    """The Admin console (server-rendered, session cookie)."""

    weight = 2
    wait_time = _AppUser.wait_time

    def on_start(self) -> None:
        self.cookie = {"Cookie": f"sessionid={next(_ADMINS)['sessionid']}"}

    def _open(self, path: str, name: str) -> None:
        self.client.get(path, name=f"admin console {name}", headers=self.cookie)

    @task(3)
    def overview(self) -> None:
        self._open("/admin/", "overview")

    @task(2)
    def people(self) -> None:
        self._open("/admin/users/", "people")

    @task(2)
    def deals(self) -> None:
        self._open("/admin/marketplace/deals/", "deals")

    @task(2)
    def deal(self) -> None:
        self._open(f"/admin/marketplace/deals/{random.choice(SAMPLE_DEALS)}/", "deal detail")

    @task(1)
    def disputes(self) -> None:
        self._open("/admin/disputes/", "disputes")

    @task(1)
    def kyc_queue(self) -> None:
        self._open("/admin/verification/kyc/", "kyc queue")

    @task(1)
    def requests(self) -> None:
        # The seeded Super Admins hold no Finance role, so the Finance pages
        # answer 404 here; their cost is K3/K7's (about 0.5-0.6 s each).
        self._open("/admin/marketplace/requests/", "requests")
