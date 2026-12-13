"""Authentication and public browsing throttles.

Algerian mobile carriers put hundreds of people behind one IPv4 address
(carrier-grade NAT), so on a public read a per-address bucket is shared by
every guest on that network. Those reads therefore count a guest, a caller
without an account, on one roomy per-address scope, `discovery_guest`, and
nothing else; a member is never counted there and keeps the per-member
throttles the view already had. Every other endpoint keeps the shared `anon`
and `user` rates.
"""

from __future__ import annotations

import re
from hashlib import sha256

from django.contrib.auth import get_user_model
from django.db import transaction
from rest_framework.throttling import (
    AnonRateThrottle,
    ScopedRateThrottle,
    SimpleRateThrottle,
    UserRateThrottle,
)


class AccountEmailThrottle(SimpleRateThrottle):
    """Count the same address across networks without storing an email in cache."""

    def get_cache_key(self, request, view):
        data = request.data
        email = data.get("email") if isinstance(data, dict) else None
        if not isinstance(email, str) or not email.strip():
            return None
        digest = sha256(email.strip().lower().encode(errors="surrogatepass")).hexdigest()
        return self.cache_format % {"scope": self.scope, "ident": digest}

    @transaction.atomic
    def allow_request(self, request, view):
        # Serialize DRF's cache read/modify/write across workers for an existing account.
        email = request.data.get("email") if isinstance(request.data, dict) else None
        # This also runs before validation. PostgreSQL text cannot contain NUL or surrogates.
        if isinstance(email, str) and email.strip() and not re.search(r"[\x00\ud800-\udfff]", email):
            get_user_model().objects.select_for_update(no_key=True).filter(
                email=email.strip().lower()
            ).exists()
        return super().allow_request(request, view)

    def at_limit(self, request, view):
        """Read the same rolling window without charging a successful proof."""
        key = self.get_cache_key(request, view)
        if key is None or not self.rate:
            return False
        cutoff = self.timer() - self.duration
        return sum(t > cutoff for t in self.cache.get(key, [])) >= self.num_requests


class LoginAccountThrottle(AccountEmailThrottle):
    scope = "login_account"


class ResetAccountThrottle(AccountEmailThrottle):
    scope = "password_reset_account"


class ResetEmailThrottle(ResetAccountThrottle):
    """Bound mail delivery independently of guesses, even for unknown addresses."""

    cache_format = "send_" + ResetAccountThrottle.cache_format


class GuestRateThrottle(AnonRateThrottle):
    """The `discovery_guest` bucket, per address, for a guest only."""

    scope = "discovery_guest"


class _MembersOnly:
    """Counts a member only: a guest is answered by `GuestRateThrottle`."""

    def get_cache_key(self, request, view):
        if not (request.user and request.user.is_authenticated):
            return None
        return super().get_cache_key(request, view)


class MemberRateThrottle(_MembersOnly, UserRateThrottle):
    """The shared per-member `user` rate."""


class MemberScopedRateThrottle(_MembersOnly, ScopedRateThrottle):
    """The view's `throttle_scope`, per member."""


#: The throttles of a public read: a guest by address on `discovery_guest`, a
#: member on the `user` rate.
PUBLIC_READ_THROTTLES = (GuestRateThrottle, MemberRateThrottle)
