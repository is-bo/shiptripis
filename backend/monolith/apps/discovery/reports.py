"""Reporting a public listing, blocking its owner, and staff's decisions (A2).

A member reports a public profile, a listed trip or a listed request once, with
a reason and an optional note. The target is resolved through the same rules
every public read uses, so a hidden or vanished listing answers `not_found`
and never says it exists. Reporting your own listing is refused. Staff decide
all the open reports of one target together (`dismiss` or `actioned`), with a
reason that is audited and stays internal.

A report changes no deal, no payment and no deposit; blocking reuses
`apps.accounts.blocks` and likewise moves no money.
"""

from __future__ import annotations

from django.db import IntegrityError, transaction
from django.utils import timezone

from apps.accounts.blocks import block
from apps.core.marketplace_policy import marketplace_policy

from .errors import DiscoveryError
from .listings import listable_journeys, listable_requests
from .models import ListingReport
from .profiles import visible_profiles

#: Trust staff decide reports, as they moderate chat messages and reviews.
MODERATE_PERMISSION = "review_safety"

ACTION_DISMISS = "dismiss"
ACTION_ACTIONED = "actioned"
ACTIONS = (ACTION_DISMISS, ACTION_ACTIONED)

#: The audit action each decision writes.
AUDIT_ACTIONS = {
    ACTION_DISMISS: "discovery.listing_reports_dismissed",
    ACTION_ACTIONED: "discovery.listing_reports_actioned",
}

MAX_NOTE_LENGTH = 500
MAX_REASON_LENGTH = 500


def _not_found() -> DiscoveryError:
    return DiscoveryError("not_found", "This listing is not available.", status=404)


def visible_target(*, kind: str, public_id=None, target_id=None) -> tuple[int, int]:
    """`(target_id, owner_id)` when the caller may currently see this listing.

    The switches and the public visibility rules are read at this moment; a
    hidden, unlisted or vanished target is the same `not_found` answer.
    """

    policy = marketplace_policy()
    at = timezone.now()
    if kind == ListingReport.Kind.PROFILE:
        if not policy.discovery.profiles_enabled:
            raise _not_found()
        row = (
            visible_profiles()
            .filter(public_id=public_id)
            .values_list("pk", "user_id")
            .first()
        )
    elif kind == ListingReport.Kind.TRIP:
        if not policy.discovery.listings_enabled:
            raise _not_found()
        row = (
            listable_journeys(at=at, sea_legs_enabled=policy.sea_legs_enabled)
            .filter(pk=target_id)
            .values_list("pk", "traveler_id")
            .first()
        )
    elif kind == ListingReport.Kind.REQUEST:
        if not policy.discovery.listings_enabled:
            raise _not_found()
        row = (
            listable_requests(at=at)
            .filter(pk=target_id)
            .values_list("pk", "sender_id")
            .first()
        )
    else:
        raise DiscoveryError("report_kind_invalid", "Choose a kind.", status=400)
    if row is None:
        raise _not_found()
    return int(row[0]), int(row[1])


def file_report(
    *,
    kind: str,
    public_id,
    target_id,
    reporter,
    reason: str,
    note: str = "",
) -> tuple[ListingReport, bool]:
    """Record the reporter's one report on this listing. Returns `(report, created)`.

    A second report answers the first one, unchanged. The caller's view has
    already proved the target is one the reporter can see.
    """

    if reason not in ListingReport.Reason.values:
        raise DiscoveryError("report_reason_invalid", "Choose a reason.", status=400)
    target_id, subject_id = visible_target(
        kind=kind, public_id=public_id, target_id=target_id
    )
    if subject_id == reporter.pk:
        raise DiscoveryError(
            "own_content", "You cannot report your own listing.", status=400
        )
    existing = ListingReport.objects.filter(
        reporter=reporter, kind=kind, target_id=target_id
    ).first()
    if existing is not None:
        return existing, False
    try:
        with transaction.atomic():
            report = ListingReport.objects.create(
                kind=kind,
                target_id=target_id,
                subject_id=subject_id,
                reporter=reporter,
                reason=reason,
                note=(note or "").strip()[:MAX_NOTE_LENGTH],
            )
    except IntegrityError:
        return (
            ListingReport.objects.get(
                reporter=reporter, kind=kind, target_id=target_id
            ),
            False,
        )
    return report, True


def block_target(*, kind: str, public_id=None, target_id=None, blocker) -> None:
    """Block the owner of a listing the caller can currently see. Idempotent."""

    target_id, subject_id = visible_target(
        kind=kind, public_id=public_id, target_id=target_id
    )
    if subject_id == blocker.pk:
        raise DiscoveryError(
            "own_content", "You cannot block your own listing.", status=400
        )
    block(blocker=blocker, blocked_id=subject_id)


# --- staff decisions ----------------------------------------------------------


def _require_moderator(actor) -> None:
    from apps.admin_panel.permissions import has_admin_permission

    if not has_admin_permission(actor, MODERATE_PERMISSION):
        raise DiscoveryError(
            "permission_denied", "You cannot decide reported listings.", status=403
        )


def _staff_reason(reason: str) -> str:
    reason = (reason or "").strip()
    if not reason:
        raise DiscoveryError("reason_required", "A reason is required.", status=400)
    return reason[:MAX_REASON_LENGTH]


def decide(*, kind: str, target_id: int, actor, action: str, reason: str) -> int:
    """Apply one staff decision to every open report of one target. Audited."""

    from apps.admin_panel.permissions import refuse_own_subject
    from apps.admin_panel.services import record_admin_action

    if action not in ACTIONS:
        raise DiscoveryError("moderation_action_invalid", "Unknown decision.", status=400)
    _require_moderator(actor)
    reason = _staff_reason(reason)
    with transaction.atomic():
        open_reports = list(
            ListingReport.objects.select_for_update()
            .filter(kind=kind, target_id=target_id, status=ListingReport.Status.OPEN)
            .values_list("pk", "subject_id")
        )
        if not open_reports:
            raise DiscoveryError(
                "moderation_unchanged",
                "There are no open reports on this listing.",
                status=409,
            )
        own_report = ListingReport.objects.filter(
            kind=kind, target_id=target_id, reporter_id=actor.pk
        ).exists()
        refuse_own_subject(
            actor.pk, *(subject for _, subject in open_reports), actor.pk if own_report else None
        )
        open_ids = [pk for pk, _ in open_reports]
        at = timezone.now()
        closed_as = (
            ListingReport.Status.DISMISSED
            if action == ACTION_DISMISS
            else ListingReport.Status.ACTIONED
        )
        closed = ListingReport.objects.filter(
            pk__in=open_ids, status=ListingReport.Status.OPEN
        ).update(
            status=closed_as,
            decided_by=actor,
            decided_at=at,
            decision_reason=reason,
        )
        record_admin_action(
            actor=actor,
            action=AUDIT_ACTIONS[action],
            target_type="discovery.listingreport",
            target_id=f"{kind}:{target_id}",
            before={"open_reports": len(open_ids)},
            after={"open_reports": len(open_ids) - closed, "status": closed_as},
            reason=reason,
            metadata={
                "kind": kind,
                "target_id": target_id,
                "reports_closed": closed,
            },
        )
    return closed
