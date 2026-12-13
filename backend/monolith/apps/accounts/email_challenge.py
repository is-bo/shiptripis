"""Additional mailbox proof after distributed credential failures."""

import secrets
from datetime import timedelta
from uuid import uuid4

from django.contrib.auth.hashers import check_password, make_password
from django.utils import timezone
from django.utils.crypto import salted_hmac
from rest_framework.response import Response

from apps.notifications.models import OutboundMessage
from apps.notifications.outbox import enqueue_secret_message

from .models import EmailChallenge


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


def confirm_email_code(user, code, *, reset=None):
    """The caller holds the user lock until issue or consumption commits."""
    purpose = "reset" if reset else "login"
    now = timezone.now()
    binding = salted_hmac(
        "accounts.email_challenge",
        f"{user.pk}:{user.email}:{user.session_epoch}:{purpose}:{reset.pk if reset else ''}",
        algorithm="sha256",
    ).hexdigest()
    challenge = EmailChallenge.objects.filter(user=user, purpose=purpose).first()
    current = challenge and challenge.binding == binding and challenge.expires_at > now
    if code:
        if not current or challenge.attempts >= 5:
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
    EmailChallenge.objects.update_or_create(
        user=user, purpose=purpose,
        defaults={
            "binding": binding, "code_hash": make_password(plaintext),
            "attempts": 0, "sent_at": now, "expires_at": expires_at,
        },
    )
    enqueue_secret_message(
        kind=OutboundMessage.Kind.EMAIL_VERIFICATION,
        key=f"account_challenge:{uuid4().hex}",
        context={"challenge": purpose},
        to_email=user.email, recipient_user_id=user.pk,
        secret=plaintext, secret_expires_at=expires_at,
    )
    return False
