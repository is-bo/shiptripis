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

from hashlib import sha256

from django.conf import settings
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

    @classmethod
    def record_failure(cls, request, view):
        throttle = cls()
        if not throttle.allow_request(request, view):
            view.throttled(request, throttle.wait())


class LoginAccountThrottle(AccountEmailThrottle):
    scope = "login_account"


class ResetAccountThrottle(AccountEmailThrottle):
    scope = "password_reset_account"


class ResetEmailThrottle(ResetAccountThrottle):
    """Bound mail delivery independently of guesses, even for unknown addresses."""

    cache_format = "send_" + ResetAccountThrottle.cache_format

    def __init__(self):
        super().__init__()
        if self.rate:
            self.duration = min(self.duration, settings.PASSWORD_RESET_CODE_TTL_SECONDS)


class ResetEmailLimitCheck(ResetEmailThrottle):
    """A bad confirmation respects the send limit without consuming a send."""

    def throttle_success(self):
        return True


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
