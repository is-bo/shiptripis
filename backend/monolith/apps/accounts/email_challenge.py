"""Additional mailbox proof after distributed credential failures."""

import secrets
from datetime import timedelta

from django.contrib.auth.hashers import check_password, make_password
from django.utils import timezone
from django.utils.crypto import salted_hmac
from rest_framework.response import Response

from apps.notifications.models import OutboundMessage
from apps.notifications.outbox import enqueue_secret_message

from .models import EmailChallenge


MAX_ATTEMPTS = 5
PURPOSES = frozenset({"login", "reset", "payout"})


def challenge_response(request):
    # A guesser at the limit must not learn whether the password or reset code matched.
    supplied = isinstance(request.data, dict) and bool(request.data.get("email_code"))
    return Response(
        {
            "code": "email_challenge_invalid" if supplied else "email_challenge_required",
            "detail": (
                "Check your details and the latest email code."
                if supplied else "If your details are correct, check your email for a new code."
            ),
        },
        status=429,
    )


def _binding(user, purpose, reset=None, *, account_ref: str = ""):
    return salted_hmac(
        "accounts.email_challenge",
        f"{user.pk}:{user.email}:{user.session_epoch}:{purpose}:{reset.pk if reset else ''}:{account_ref}",
        algorithm="sha256",
    ).hexdigest()


def can_deliver_challenge(row):
    """A queued message can outlive the credentials that authorized it."""
    if row.purpose not in PURPOSES:
        return False
    reset = None
    account_ref = ""
    if row.purpose == "reset":
        reset = row.user.password_reset_codes.order_by("-created_at", "-pk").first()
        if not reset or not reset.is_active():
            return False
    elif row.purpose == "payout":
        from django.core.exceptions import PermissionDenied, ValidationError
        from apps.finance.payout_accounts import destination_account
        from apps.finance.payout_profiles import member_refusal

        if member_refusal(row.user) is not None:
            return False
        try:
            _, account = destination_account(row.user)
        except (ValidationError, PermissionDenied):
            return False
        account_ref = str(account.public_reference)
    return (
        row.expires_at > timezone.now() and row.attempts < MAX_ATTEMPTS
        and row.binding == _binding(row.user, row.purpose, reset, account_ref=account_ref)
    )


def confirm_email_code(user, code, *, reset=None, purpose=None, account_ref: str = ""):
    """The caller holds the user lock until issue or consumption commits."""
    if purpose is None:
        purpose = "reset" if reset else "login"
    if purpose not in PURPOSES:
        raise ValueError("Unsupported email challenge purpose.")
    if purpose == "reset" and reset is None:
        raise ValueError("Reset email challenge requires a password reset code.")
    if purpose != "reset" and reset is not None:
        raise ValueError("Only reset email challenges accept a password reset code.")
    if purpose == "payout":
        if not account_ref or not user.is_email_verified or not user.email:
            return False
    elif account_ref:
        raise ValueError("Only payout email challenges bind a payout account.")

    now = timezone.now()
    binding = _binding(user, purpose, reset, account_ref=account_ref)
    challenge = EmailChallenge.objects.filter(user=user, purpose=purpose).first()
    current = challenge and challenge.binding == binding and challenge.expires_at > now
    if code:
        if not current or challenge.attempts >= MAX_ATTEMPTS:
            return False
        if check_password(code, challenge.code_hash):
            challenge.delete()
            return True
        challenge.attempts += 1
        challenge.save(update_fields=("attempts",))
        return False

    if current and now - challenge.sent_at < timedelta(minutes=1):
        return False
    plaintext = f"{secrets.randbelow(1_000_000):06d}"
    expires_at = now + timedelta(minutes=10)
    if reset:
        expires_at = min(expires_at, reset.expires_at)
    # Rotate the row id so a delayed email for the old code becomes undeliverable.
    if challenge:
        challenge.delete()
    challenge = EmailChallenge.objects.create(
        user=user, purpose=purpose, binding=binding, code_hash=make_password(plaintext),
        sent_at=now, expires_at=expires_at,
    )
    enqueue_secret_message(
        kind=OutboundMessage.Kind.EMAIL_VERIFICATION,
        key=f"account_challenge:{challenge.pk}",
        context={"challenge": purpose},
        to_email=user.email, recipient_user_id=user.pk,
        secret=plaintext, secret_expires_at=expires_at,
    )
    return False
