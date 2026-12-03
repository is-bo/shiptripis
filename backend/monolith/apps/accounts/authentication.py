"""The member API's bearer-token authentication.

A member token proves only that a password was checked once. Staff work needs
the console's second step, which a token cannot carry, so a staff account's
token is refused on every member route rather than being granted the powers a
staff flag used to bring (`apps.admin_panel.staff_api` is the only staff door).
"""

from __future__ import annotations

from rest_framework.exceptions import AuthenticationFailed
from rest_framework_simplejwt.authentication import JWTAuthentication


class MemberJWTAuthentication(JWTAuthentication):
    """Refuse a bearer token that belongs to a staff account."""

    def get_user(self, validated_token):
        user = super().get_user(validated_token)
        if user.is_staff:
            raise AuthenticationFailed(
                "Staff accounts sign in to the Wassla console, not the app.",
                code="staff_account",
            )
        return user
