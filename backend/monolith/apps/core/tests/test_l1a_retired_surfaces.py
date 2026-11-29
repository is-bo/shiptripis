"""L1A: what a retired backend surface answers now.

Every route L1A removed is simply not routed any more and answers ``404``,
including the six paths that used to answer ``410``: the app was never
released, so no stale client needs an explicit refusal. The inventory
(``docs/WASSLA_L1_CLEANUP_INVENTORY.md``) lists the evidence for each removal.

Literal paths, never ``reverse()``: the names of removed routes no longer exist.
"""

from __future__ import annotations

from rest_framework.test import APIClient, APITestCase

from apps.accounts.models import User


def _user(email: str, suffix: str) -> User:
    return User.objects.create_user(
        username=email,
        email=email,
        password="Sup3rStrongPass!",
        full_name=f"User {suffix}",
        phone=f"+213555000{suffix}",
        wilaya="16",
    )


def _client(user: User | None = None) -> APIClient:
    client = APIClient()
    if user is not None:
        client.force_authenticate(user=user)
    return client


#: (method, path) for every route L1A removed outright.
REMOVED = (
    # Pre-V1 matching writes, delivery create, DZD quote and ProductRequest
    # create (these answered 410 until L1A).
    ("post", "/api/matches/apply"),
    ("post", "/api/matches/apply-to-trip"),
    ("post", "/api/matches/1/offers/counter"),
    ("post", "/api/parcels/delivery"),
    ("get", "/api/parcels/quote/delivery"),
    ("post", "/api/parcels/product"),
    # Legacy DZD payment intents and the unauthenticated mock webhook.
    ("get", "/api/payments/intents"),
    ("post", "/api/payments/intents/create"),
    ("get", "/api/payments/intents/1"),
    ("post", "/api/payments/intents/1/cancel"),
    ("post", "/api/payments/intents/1/refund"),
    ("post", "/api/payments/webhook/mock"),
    # Legacy DZD wallets and withdrawals.
    ("get", "/api/wallets"),
    ("get", "/api/wallets/DZD"),
    ("get", "/api/wallets/DZD/entries"),
    ("get", "/api/wallets/DZD/holds"),
    ("get", "/api/withdrawals"),
    ("post", "/api/withdrawals/create"),
    # Legacy match handover codes (V1 handover lives under /api/deals/).
    ("get", "/api/matches/1/handover"),
    ("post", "/api/matches/1/handover/issue"),
    ("post", "/api/matches/1/handover/verify"),
    ("get", "/api/matches/1/handover/code"),
    # Legacy airport-based trips (V1 uses /api/journeys).
    ("get", "/api/trips"),
    ("post", "/api/trips"),
    ("get", "/api/trips/search"),
    ("get", "/api/trips/1"),
    ("post", "/api/trips/1/cancel"),
    ("post", "/api/trips/1/media"),
    ("get", "/api/airports"),
    # Superseded by find-travelers and the quote endpoint.
    ("get", "/api/matches/compatible-journeys"),
)


class RemovedRouteTests(APITestCase):
    def test_every_removed_route_answers_404(self):
        client = _client(_user("removed@example.com", "202"))
        for method, path in REMOVED:
            with self.subTest(method=method, path=path):
                response = getattr(client, method)(path, {}, format="json")
                assert response.status_code == 404, (path, response.status_code)

    def test_a_removed_route_answers_404_to_an_anonymous_caller_too(self):
        client = _client()
        for method, path in REMOVED:
            with self.subTest(method=method, path=path):
                response = getattr(client, method)(path, {}, format="json")
                assert response.status_code == 404, (path, response.status_code)
