"""An account is deleted, by its member or by staff on the member's written request
(App Store 5.1.1(v), Google Play User Data).

The one rule for deleting an account. The app shows what stands in the way
(`blockers`) and then asks for the deletion; the server checks everything
again under a lock on the member's row and decides.

**What must be finished first.** Nothing a deletion would leave half done:
an open delivery, an open dispute, an escalated or acknowledged problem report,
an unsettled payout (including an unsettled Stripe bank transfer), an unfinished
refund, a settling/contested payment, an open parcel, a future trip, or a
preservation order. Confirming with `finish_open` limits the account at once,
hides the member, closes uncommitted offers/parcels/trips through their own
services, and lets the hourly sweep erase the account once the rest finishes.

**What deletion does.** The account can never sign in again and everything
that identifies the member is wiped from it: email (replaced by an address
that cannot receive mail, so the real one is free to sign up again), name,
phone, region, language, password, linked Google and Apple identities, sign-in
and email codes, every session and push device, the inbox, notification
settings, route alerts, the public profile and the profile photo (its stored
object is deleted once the deletion commits). Pending emails to the member
are cancelled.

**What stays.** The records other people and the law rely on: deliveries,
payments, refunds, payouts and their payout details, ID check decisions,
reviews, problem reports, disputes and chat history. They keep pointing at the
emptied account row, which is why deletion empties the row rather than
removing it (every such reference is `PROTECT`). When the erased member ever
paid or was paid (a succeeded payment, a refund, or a paid payout), their full name
is sealed on the completed deletion request (`retained_name_sealed`) and read
only by Finance on the person's Payments tab through an audited reveal.

**Sign in with Apple.** A member who has an Apple identity must have it
revoked (`apple_revoke`). The app sends a fresh authorization code; the server
exchanges it before confirming, keeps the token sealed until erasure, and
revokes before erasing so an unreachable Apple keeps the account limited and
the hourly pass retries.

**By staff.** The public page promises deletion by email, for a member who can no
longer open the app. `staff_actions.delete_account` uses the same confirm ->
advance path without an Apple authorization code, so the member is told to
remove Wassla in their Apple account themselves (Apple TN3194). Staff may also
delete a banned account: `is_banned` stays true on the emptied row and a keyed
HMAC of the email (`banned_email_hash`) blocks re-registration for 3 years.
Requests open for more than 25 days are flagged for staff follow-up.
"""

from __future__ import annotations

import logging
import uuid
from dataclasses import dataclass
from datetime import timedelta

from django.contrib.auth import get_user_model
from django.db import transaction
from django.db.models import F, OuterRef, Q, Subquery
from django.utils import timezone

from . import apple_revoke, google, photos, sessions
from .models import (
    AccountDeletionRequest,
    EmailChallenge,
    EmailVerificationCode,
    OAuthIdentity,
    PasswordResetCode,
)

logger = logging.getLogger(__name__)

#: An open request: posted (or waiting for its deposit) and not yet closed.
BLOCKER_REQUESTS = "open_requests"
#: A published journey with a departure still to come. The stored status never moves
#: past "active" by itself, and a parcel on a departed trip is an open delivery.
BLOCKER_JOURNEYS = "active_journeys"
#: A delivery (as sender or traveler) that has not closed.
BLOCKER_DELIVERIES = "open_deliveries"
#: A payout to the member that has not been paid or cancelled (or whose bank transfer has not settled).
BLOCKER_PAYOUTS = "pending_payouts"
#: A refund to the member that has not finished.
BLOCKER_REFUNDS = "pending_refunds"
#: A dispute on one of the member's deliveries that is still open.
BLOCKER_DISPUTES = "open_disputes"
#: A problem report staff are handling (escalated or acknowledged) on their deal.
BLOCKER_PROBLEMS = "open_problems"
#: A non-terminal payment attempt, attention item, or open provider dispute on their orders.
BLOCKER_PAYMENTS = "pending_payments"
BLOCKER_PRESERVATION = "preservation_order"

#: In the order the app lists them.
BLOCKERS = (
    BLOCKER_DELIVERIES,
    BLOCKER_DISPUTES,
    BLOCKER_PROBLEMS,
    BLOCKER_PAYOUTS,
    BLOCKER_REFUNDS,
    BLOCKER_PAYMENTS,
    BLOCKER_REQUESTS,
    BLOCKER_JOURNEYS,
    BLOCKER_PRESERVATION,
)

_CLOSED_REQUEST_STATUSES = ("completed", "cancelled", "expired", "rejected")
_OPEN_JOURNEY_STATUSES = ("pending_verification", "active", "in_progress")
_CLOSED_DEAL_STATUSES = (
    "completed",
    "cancelled",
    "expired",
    "refunded",
    "partially_refunded",
    "payment_failed",
)
_SETTLED_PAYOUT_STATUSES = ("paid", "cancelled")
_OPEN_REFUND_STATUSES = ("pending", "processing")

#: The domain of the address a deleted account keeps. `.invalid` is reserved
#: (RFC 2606): no mail can ever be delivered there.
DELETED_EMAIL_DOMAIN = "deleted.wassla.invalid"
#: How long a banned deleted account's email stays blocked from signing up again.
BANNED_EMAIL_BLOCK_DURATION = timedelta(days=365 * 3)
#: After 25 days open, staff are reminded to write to the member and say what is still open.
DELETION_FOLLOWUP_AFTER = timedelta(days=25)
DELETION_FOLLOWUP_NOTICE = (
    "Waiting for more than 25 days. Write to them and say what is still open."
)


class AccountDeletionRefused(Exception):
    """Deletion refused, with a stable code, an HTTP status and extra fields."""

    def __init__(self, code: str, status: int, **fields):
        super().__init__(code)
        self.code = code
        self.status = status
        self.fields = fields

    @property
    def payload(self) -> dict:
        return {"code": self.code, **self.fields}


@dataclass(frozen=True, slots=True)
class DeletionCheck:
    """What the app needs to show before the member confirms."""

    blockers: tuple[str, ...]
    password_required: bool
    apple_authorization_required: bool
    google_authorization_required: bool
    request: AccountDeletionRequest | None


def blockers_for(user) -> tuple[str, ...]:
    """Every blocker that stands for ``user`` now, in `BLOCKERS` order."""

    from apps.core.case_retention import (
        on_hold,
        open_provider_disputes,
        unsettled_bank_payouts,
    )
    from apps.deals.models import Deal
    from apps.disputes.models import Dispute
    from apps.finance.models import PaymentAttempt, PaymentRefund, Payout
    from apps.finance.operations import payment_attention_queryset
    from apps.parcels.models import ParcelRequest
    from apps.problems.models import ShipmentProblem
    from apps.trips.models import Journey

    party = Q(sender=user) | Q(traveler=user)
    deal_party = Q(deal__sender=user) | Q(deal__traveler=user)
    payouts = Payout.objects.filter(traveler=user)
    attempts = PaymentAttempt.objects.filter(order__owner=user)
    found = {
        BLOCKER_PRESERVATION: on_hold(user.pk),
        BLOCKER_REQUESTS: ParcelRequest.objects.filter(sender=user)
        .exclude(status__in=_CLOSED_REQUEST_STATUSES)
        .exists(),
        BLOCKER_JOURNEYS: Journey.objects.filter(
            traveler=user, status__in=_OPEN_JOURNEY_STATUSES, legs__depart_at__gt=timezone.now()
        ).exists(),
        BLOCKER_DELIVERIES: Deal.objects.filter(party)
        .exclude(status__in=_CLOSED_DEAL_STATUSES)
        .exists(),
        BLOCKER_PAYOUTS: payouts.exclude(status__in=_SETTLED_PAYOUT_STATUSES).exists()
        or unsettled_bank_payouts(payouts),
        BLOCKER_REFUNDS: PaymentRefund.objects.filter(order__owner=user)
        .filter(Q(status__in=_OPEN_REFUND_STATUSES) | Q(requires_manual_action=True))
        .exists(),
        BLOCKER_DISPUTES: Dispute.objects.filter(
            deal_party, status__in=Dispute.ACTIVE_STATUSES
        ).exists(),
        BLOCKER_PROBLEMS: ShipmentProblem.objects.filter(
            deal_party,
            status__in=(ShipmentProblem.Status.ESCALATED, ShipmentProblem.Status.ACKNOWLEDGED),
        ).exists(),
        BLOCKER_PAYMENTS: attempts.exclude(status__in=PaymentAttempt.TERMINAL_STATUSES).exists()
        or payment_attention_queryset(attempts).exists()
        or open_provider_disputes(attempts),
    }
    return tuple(code for code in BLOCKERS if found[code])


def lock_member(user_id: int):
    return get_user_model().objects.select_for_update(no_key=True).filter(pk=user_id).first()


def refuse_leaving(user_id: int):
    """Lock a member's row and refuse if deletion is confirmed; return the locked row."""

    member = lock_member(user_id)
    if member is not None and member.deletion_confirmed_at is not None:
        from .permissions import leaving_refusal

        raise leaving_refusal()
    return member


def is_leaving(user) -> bool:
    return getattr(user, "deletion_confirmed_at", None) is not None


def is_banned_email(email: str, *, now=None) -> bool:
    """True when ``email`` belongs to a banned account erased within the block window."""

    normalized = (email or "").strip().lower()
    if not normalized:
        return False
    from apps.finance.sensitive_data import banned_email_fingerprint

    cutoff = (now or timezone.now()) - BANNED_EMAIL_BLOCK_DURATION
    blocked = AccountDeletionRequest.objects.filter(
        status=AccountDeletionRequest.Status.COMPLETED, completed_at__gte=cutoff
    ).exclude(banned_email_hash="")
    # Sign-up needs the payout keys only once an address is really blocked.
    return (
        blocked.exists()
        and blocked.filter(banned_email_hash=banned_email_fingerprint(normalized)).exists()
    )


def _has_payment_history(user) -> bool:
    from apps.finance.models import PaymentAttempt, PaymentRefund, Payout

    return (
        PaymentAttempt.objects.filter(
            Q(order__owner=user) | Q(payer=user),
            status=PaymentAttempt.Status.SUCCEEDED,
        ).exists()
        or PaymentRefund.objects.filter(
            Q(order__owner=user) | Q(attempt__payer=user)
        ).exists()
        or Payout.objects.filter(traveler=user, status=Payout.Status.PAID).exists()
    )


def reveal_retained_name(*, actor, user_id: int, reason: str) -> str:
    """Audited Finance read of a deleted member's name kept for accounting."""

    from django.core.exceptions import PermissionDenied, ValidationError

    from apps.admin_panel.permissions import has_admin_permission, refuse_own_subject
    from apps.admin_panel.services import record_admin_action
    from apps.finance.sensitive_data import decrypt

    if not has_admin_permission(actor, "view_payout_sensitive"):
        raise PermissionDenied("Finance sensitive capability required.")
    refuse_own_subject(actor.pk, user_id)
    cleaned = (reason or "").strip()
    if not cleaned or len(cleaned) > 500:
        raise ValidationError("Enter a reason of up to 500 characters.")
    person = get_user_model().objects.get(pk=user_id)
    req = (
        AccountDeletionRequest.objects.filter(
            user_id=user_id, status=AccountDeletionRequest.Status.COMPLETED
        )
        .exclude(retained_name_sealed="")
        .order_by("-completed_at", "-pk")
        .first()
    )
    if req is None:
        raise ValidationError("No retained name is recorded for this account.")
    name = decrypt(
        req.retained_name_sealed,
        model="AccountDeletionRequest",
        record=req.reference,
        field="retained_name",
    )
    record_admin_action(
        actor=actor,
        action="account.retained_name_revealed",
        target=person,
        reference=req.reference,
        before={"revealed": False},
        after={"revealed": True},
        reason=cleaned,
    )
    return name


def has_apple_identity(user) -> bool:
    return OAuthIdentity.objects.filter(
        user=user, provider=OAuthIdentity.Provider.APPLE
    ).exists()


def hold_active_member(user_id: int) -> bool:
    """Lock a member's row the way deletion does; False once it is not active.

    Opening something deletion waits for (a request, a published journey)
    takes this lock first, so it either commits before deletion reads its
    blockers again or sees the account already gone.
    """

    return (
        get_user_model()
        .objects.select_for_update(no_key=True)
        .filter(pk=user_id, is_active=True)
        .exists()
    )


def open_request(user) -> AccountDeletionRequest | None:
    """The member's open deletion request, if a blocked attempt opened one."""

    return AccountDeletionRequest.objects.filter(
        user=user, status=AccountDeletionRequest.Status.OPEN
    ).first()


GOOGLE_PROOF_MAX_AGE_SECONDS = 300


def _google_only(user, *, apple):
    return not user.has_usable_password() and not apple and OAuthIdentity.objects.filter(
        user=user, provider=OAuthIdentity.Provider.GOOGLE
    ).exists()


def _google_proof(token):
    if not token:
        raise AccountDeletionRefused("google_authorization_required", 409)
    try:
        return google.verify_id_token(token)
    except google.GoogleAuthUnavailable:
        raise AccountDeletionRefused("google_authorization_unavailable", 503) from None
    except google.GoogleAuthError:
        raise AccountDeletionRefused("google_authorization_refused", 400) from None


def _check_google_proof(user, claims):
    subject = claims.get("sub")
    issued_at = claims.get("iat")
    if (
        not isinstance(subject, str) or not subject
        or type(issued_at) is not int
        or not 0 <= int(timezone.now().timestamp()) - issued_at <= GOOGLE_PROOF_MAX_AGE_SECONDS
        or not OAuthIdentity.objects.select_for_update().filter(
            user=user, provider=OAuthIdentity.Provider.GOOGLE, subject=subject
        ).exists()
    ):
        raise AccountDeletionRefused("google_authorization_refused", 400)


def _apple_seal_id(reference: str) -> uuid.UUID:
    return uuid.uuid5(uuid.NAMESPACE_OID, f"account-deletion:{reference}")


def _seal_apple(reference: str, pair: tuple[str, str]) -> str:
    from apps.notifications.secrets import seal

    return seal(secret_id=_apple_seal_id(reference), purpose="apple_revoke_token", plaintext=f"{pair[1]}:{pair[0]}")


def _unseal_apple(reference: str, sealed: str) -> tuple[str, str]:
    from apps.notifications.secrets import OutboundSecretError, unseal

    hint, sep, token = unseal(
        secret_id=_apple_seal_id(reference), purpose="apple_revoke_token", sealed_value=sealed
    ).partition(":")
    if not sep or not token:
        raise OutboundSecretError("Sealed Apple token is malformed.")
    return token, hint


def _hide_member(user, *, now) -> None:
    from apps.discovery.models import PublicProfile, RouteAlert

    RouteAlert.objects.filter(user=user).delete()
    # Other members' alerts that follow this member stop: there is nothing left to follow.
    RouteAlert.objects.filter(subject_user=user, is_active=True).update(
        is_active=False, deactivated_at=now
    )
    PublicProfile.objects.filter(user=user).delete()
    photos.erase(user)


def check(user) -> DeletionCheck:
    apple = has_apple_identity(user)
    return DeletionCheck(
        blockers=blockers_for(user),
        password_required=user.has_usable_password(),
        apple_authorization_required=apple,
        google_authorization_required=_google_only(user, apple=apple),
        request=open_request(user) if is_leaving(user) else None,
    )


def confirm_leaving(
    user, *, blockers: tuple[str, ...] | None = None, apple_token: tuple[str, str] | None = None
) -> AccountDeletionRequest:
    """Confirm deletion under the member lock: set timestamp, keep one request, hide member."""

    now = timezone.now()
    if user.deletion_confirmed_at is None:
        user.deletion_confirmed_at = now
        user.save(update_fields=("deletion_confirmed_at",))
    codes = list(blockers_for(user) if blockers is None else blockers)
    request = open_request(user)
    if request is None:
        request = AccountDeletionRequest(user=user, blockers=codes)
        if apple_token is not None:
            request.apple_token_sealed = _seal_apple(request.reference, apple_token)
        request.save()
    else:
        request.blockers = codes
        fields = ["blockers", "updated_at"]
        if apple_token is not None:
            request.apple_token_sealed = _seal_apple(request.reference, apple_token)
            fields.append("apple_token_sealed")
        request.save(update_fields=fields)
    # Every public surface already hides a leaving member; under a preservation
    # order nothing is removed until erasure.
    if BLOCKER_PRESERVATION not in codes:
        _hide_member(user, now=now)
    return request


def advance_leaving(user_id: int, *, notify_completion: bool = False) -> bool:
    """Close uncommitted work, re-check blockers, revoke Apple and erase; True once erased."""

    from django.http import Http404
    from apps.matching.models import Match, Offer
    from apps.matching.views import decline_offer
    from apps.notifications.secrets import OutboundSecretError
    from apps.parcels.models import DeliveryRequest
    from apps.parcels.services import ParcelCancellationError, cancel_delivery_request
    from apps.trips.models import Journey
    from apps.trips.services import JourneyDomainError, cancel_journey

    user = get_user_model().objects.filter(
        pk=user_id, deletion_confirmed_at__isnull=False, deleted_at__isnull=True
    ).first()
    if user is None:
        return get_user_model().objects.filter(pk=user_id, deleted_at__isnull=False).exists()

    for offer_id in list(
        Offer.objects.filter(
            match__traveler_id=user.pk, match__status=Match.Status.PENDING, status=Offer.Status.PENDING
        ).exclude(proposer_id=user.pk).order_by("pk").values_list("pk", flat=True)
    ):
        try:
            decline_offer(offer_id=offer_id, actor=user)
        except Http404:
            pass
    for request_id in list(
        DeliveryRequest.objects.filter(sender_id=user.pk)
        .exclude(status__in=_CLOSED_REQUEST_STATUSES).order_by("pk").values_list("pk", flat=True)
    ):
        try:
            cancel_delivery_request(request_id=request_id, actor_id=user.pk)
        except (ParcelCancellationError, DeliveryRequest.DoesNotExist):
            pass
    for journey in list(
        Journey.objects.filter(
            traveler_id=user.pk, status__in=_OPEN_JOURNEY_STATUSES, legs__depart_at__gt=timezone.now()
        ).distinct().order_by("pk")
    ):
        try:
            cancel_journey(journey=journey, actor=user)
        except (JourneyDomainError, Journey.DoesNotExist):
            pass

    blockers = blockers_for(user)
    AccountDeletionRequest.objects.filter(
        user_id=user.pk, status=AccountDeletionRequest.Status.OPEN
    ).update(blockers=list(blockers), updated_at=timezone.now())
    if blockers:
        return False

    req = AccountDeletionRequest.objects.filter(
        user_id=user.pk, status=AccountDeletionRequest.Status.OPEN
    ).only("pk", "reference", "apple_token_sealed").first()
    if req is not None and req.apple_token_sealed:
        try:
            token, hint = _unseal_apple(req.reference, req.apple_token_sealed)
        except OutboundSecretError:
            logger.error("accounts.deletion_apple_token_unreadable")
        else:
            try:
                apple_revoke.revoke_token(token, token_type_hint=hint)
            except apple_revoke.AppleRevokeUnavailable:
                logger.warning("accounts.deletion_apple_revoke_unavailable")
                return False

    with transaction.atomic():
        locked = lock_member(user_id)
        if locked is None:
            return False
        if locked.deleted_at is not None:
            return True
        if locked.deletion_confirmed_at is None:
            return False
        blockers = blockers_for(locked)
        if blockers:
            AccountDeletionRequest.objects.filter(
                user=locked, status=AccountDeletionRequest.Status.OPEN
            ).update(blockers=list(blockers), updated_at=timezone.now())
            return False
        _erase(locked, notify_completion=notify_completion)
        return True


def delete_account(
    user,
    *,
    password: str = "",
    apple_authorization_code: str = "",
    google_id_token: str = "",
    finish_open: bool = False,
) -> bool:
    """Confirm deletion for ``user`` and advance it; True if erased, False if limited.

    The checks that need no lock run first, so a wrong password or a blocker
    costs no call to Apple. Apple is asked before the row is locked, because a
    network call must not hold a lock; the blockers are then read again under
    the lock, so nothing opened in between is left behind.
    """

    if user.is_staff:
        raise AccountDeletionRefused("staff_account", 403)
    if user.is_banned:
        raise AccountDeletionRefused("account_disabled", 403)
    if user.has_usable_password() and not user.check_password(password or ""):
        raise AccountDeletionRefused("password_incorrect", 400)
    blockers = blockers_for(user)
    if blockers and not finish_open:
        raise AccountDeletionRefused("account_deletion_blocked", 409, blockers=list(blockers))
    apple_subject = (
        OAuthIdentity.objects.filter(user=user, provider=OAuthIdentity.Provider.APPLE)
        .values_list("subject", flat=True)
        .first()
    )
    # Only certificate verification needs the network. Match the signed subject
    # and check the age after acquiring the same account lock as erasure.
    claims = None
    if _google_only(user, apple=apple_subject is not None):
        claims = _google_proof(google_id_token)
    apple_token = None
    if apple_subject is not None:
        if not apple_authorization_code:
            raise AccountDeletionRefused("apple_authorization_required", 409)
        try:
            apple_token = apple_revoke.exchange_authorization_code(
                apple_authorization_code, apple_subject=apple_subject
            )
        except apple_revoke.AppleRevokeRefused as exc:
            raise AccountDeletionRefused("apple_authorization_refused", 400) from exc
        except apple_revoke.AppleRevokeUnavailable as exc:
            raise AccountDeletionRefused("apple_revoke_unavailable", 503) from exc

    with transaction.atomic():
        locked = lock_member(user.pk)
        if locked is None or locked.deleted_at is not None:
            raise AccountDeletionRefused("account_deleted", 410)
        if locked.is_banned or not locked.is_active:
            raise AccountDeletionRefused("account_disabled", 403)
        if locked.is_staff:
            raise AccountDeletionRefused("staff_account", 403)
        if locked.password != user.password:
            raise AccountDeletionRefused("password_incorrect", 400)
        apple = has_apple_identity(locked)
        if apple and apple_subject is None:
            raise AccountDeletionRefused("apple_authorization_required", 409)
        if claims is not None:
            _check_google_proof(locked, claims)
        elif _google_only(locked, apple=apple):
            raise AccountDeletionRefused("google_authorization_required", 409)
        blockers = blockers_for(locked)
        if blockers and not finish_open:
            raise AccountDeletionRefused("account_deletion_blocked", 409, blockers=list(blockers))
        confirm_leaving(locked, blockers=blockers, apple_token=apple_token)
    try:
        return advance_leaving(user.pk, notify_completion=False)
    except Exception:  # noqa: BLE001 - confirm committed; hourly sweep retries
        logger.exception("accounts.deletion_advance_failed user=%s", user.pk)
        return False


def sweep_leaving_accounts(*, limit: int = 100) -> int:
    """Advance up to ``limit`` leaving accounts, oldest checked first."""

    if limit <= 0:
        return 0
    open_updated = Subquery(
        AccountDeletionRequest.objects.filter(
            user_id=OuterRef("pk"), status=AccountDeletionRequest.Status.OPEN
        ).values("updated_at")[:1]
    )
    user_ids = list(
        get_user_model()
        .objects.filter(deletion_confirmed_at__isnull=False, deleted_at__isnull=True)
        .annotate(last_checked=open_updated)
        .order_by(F("last_checked").asc(nulls_first=True), "pk")
        .values_list("pk", flat=True)[:limit]
    )
    erased = 0
    for user_id in user_ids:
        try:
            if advance_leaving(user_id, notify_completion=True):
                erased += 1
        except Exception:  # noqa: BLE001 - one member must never stop the others
            logger.exception("accounts.deletion_sweep_failed user=%s", user_id)
    return erased


def _erase(user, *, notify_completion: bool = False) -> None:
    from apps.notifications.models import (
        Notification,
        NotificationPreference,
        OutboundMessage,
        PushDevice,
    )
    from apps.kyc.models import KycSubmission
    from apps.notifications.outbox import cancel_message, enqueue_message
    from apps.support.models import SupportThread
    from apps.support.services import clear_message

    now = timezone.now()
    original_email, original_language = user.email, user.preferred_language
    original_name = (user.full_name or "").strip()
    req = open_request(user)
    if req is None:
        req = AccountDeletionRequest(user=user, blockers=[])
    retained_name_sealed = ""
    if original_name and _has_payment_history(user):
        from apps.finance.sensitive_data import encrypt

        retained_name_sealed = encrypt(
            original_name,
            model="AccountDeletionRequest",
            record=req.reference,
            field="retained_name",
        )
    banned_email_hash = ""
    if user.is_banned and not original_email.endswith(f"@{DELETED_EMAIL_DOMAIN}"):
        from apps.finance.sensitive_data import banned_email_fingerprint

        banned_email_hash = banned_email_fingerprint(original_email)
    sessions.write_password(user, None)
    req.status = AccountDeletionRequest.Status.COMPLETED
    req.completed_at = now
    req.apple_token_sealed = ""
    req.retained_name_sealed = retained_name_sealed
    req.banned_email_hash = banned_email_hash
    req.save()
    thread = SupportThread.objects.select_for_update().filter(member=user).first()
    if thread is not None:
        for message in (
            thread.messages.select_for_update(of=("self",))
            .filter(from_staff=False, deal__isnull=True)
            .exclude(body="", photo_key="")
        ):
            clear_message(message, now=now)
        if thread.state != SupportThread.State.SOLVED or thread.assignee_id is not None:
            thread.state = SupportThread.State.SOLVED
            thread.waiting_since = None
            thread.assignee = None
            thread.save(update_fields=("state", "waiting_since", "assignee"))
    PushDevice.objects.filter(user=user).delete()
    Notification.objects.filter(recipient=user).delete()
    NotificationPreference.objects.filter(user=user).delete()
    for key in OutboundMessage.objects.filter(
        recipient_user=user, status=OutboundMessage.Status.PENDING
    ).values_list("key", flat=True):
        cancel_message(key=key, reason="account_deleted")
    # Mail already sent stays as a record of what was sent, without the address.
    OutboundMessage.objects.filter(recipient_user=user).update(
        to_email=f"deleted-{user.pk}@{DELETED_EMAIL_DOMAIN}"
    )
    # Remove the owner's email frozen in terminal checkout requests (open ones
    # block deletion via BLOCKER_PAYMENTS, so recovery is never broken).
    from apps.finance.models import PaymentAttempt

    for attempt in (
        PaymentAttempt.objects.select_for_update(no_key=True)
        .filter(
            Q(order__owner=user, guest_link__isnull=True) | Q(payer=user),
            status__in=PaymentAttempt.TERMINAL_STATUSES,
        )
        .exclude(checkout_request={})
        .order_by("pk")
    ):
        if attempt.checkout_request.get("customer_email"):
            attempt.checkout_request = {**attempt.checkout_request, "customer_email": ""}
            attempt.save(update_fields=("checkout_request",))
    _hide_member(user, now=now)
    # A pending ID check ends with the account; the media retention purge
    # deletes a deleted account's ID photos, selfie and ticket photos at its
    # next run, within an hour (no file work inside this transaction).
    KycSubmission.objects.filter(user=user, status=KycSubmission.Status.PENDING).update(
        status=KycSubmission.Status.EXPIRED, updated_at=timezone.now()
    )
    OAuthIdentity.objects.filter(user=user).delete()
    PasswordResetCode.objects.filter(user=user).delete()
    EmailVerificationCode.objects.filter(user=user).delete()
    EmailChallenge.objects.filter(user=user).delete()

    user.email = f"deleted-{user.pk}@{DELETED_EMAIL_DOMAIN}"
    user.username = f"deleted-{user.pk}"
    user.full_name = ""
    user.first_name = ""
    user.last_name = ""
    user.phone = ""
    user.wilaya = ""
    user.preferred_language = ""
    user.is_active = False
    user.is_email_verified = False
    user.is_phone_verified = False
    user.deleted_at = timezone.now()
    user.save(
        update_fields=(
            "email",
            "username",
            "full_name",
            "first_name",
            "last_name",
            "phone",
            "wilaya",
            "preferred_language",
            "is_active",
            "is_email_verified",
            "is_phone_verified",
            "deleted_at",
        )
    )
    if notify_completion and not original_email.endswith(f"@{DELETED_EMAIL_DOMAIN}"):
        enqueue_message(
            kind=OutboundMessage.Kind.SECURITY_EVENT,
            key=f"account_deleted:{req.reference}",
            to_email=original_email,
            recipient_user_id=None,
            language=original_language,
            context={"event": "account_deleted", "reference": req.reference},
        )
