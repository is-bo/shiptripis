"""Payout identity checks: the Trust side of manual payout-method approval.

Finance can ask for an identity check (`assign_identity_review`) and the
assigned reviewer records the Traveler's legal name from their approved ID
(`attest_identity`). Until J6.4 only the first of those had a console surface;
the second existed only as a JSON endpoint, so an assigned check could never be
completed from the console and the payout method behind it could never be
decided.

This is that surface and nothing more: the open checks, and for the reviewer a
check is assigned to, the approved ID document beside a two-field form. The
attestation is still `attest_identity`, which re-checks the capability, that the
assignment is theirs and still open, that the ID is still approved, and the
names. No name is ever shown back: an attested legal name is encrypted at rest
and only its comparison classification is ever read out.
"""

from __future__ import annotations

from django.contrib import messages
from django.core.exceptions import PermissionDenied, ValidationError
from django.core.paginator import Paginator
from django.db.models import Exists, OuterRef
from django.http import Http404
from django.urls import reverse
from django.utils import timezone
from django.utils.formats import date_format
from django.views.decorators.debug import (
    sensitive_post_parameters,
    sensitive_variables,
)

from apps.core.templatetags.console import day_label, when
from apps.finance.models import PayoutIdentityAttestation, PayoutIdentityReviewAssignment
from apps.finance.payout_profiles import attest_identity

from .console_presenters import (
    build_table,
    lead_cell,
    status_cell,
    text_cell,
)
from .console_records import person_item, record_item
from .console_payout_reviews import (
    REFUSALS,
    identity_form_values,
    reviewable_methods,
)
from .people_links import display_name, may_open_people, person_href
from .permissions import has_admin_permission
from .utils import admin_redirect, admin_url, positive_page

IDENTITY_QUEUE_QUERY = {"scope": frozenset({"mine", "all"}), "page": positive_page}


def _already_confirmed():
    """True when the Traveler has an attestation newer than the assignment.

    An assignment can go stale without being closed: Super Admin may have
    confirmed the identity on the review page while a check assigned to someone
    else was still open. That check is no longer anybody's work.
    """

    return Exists(
        PayoutIdentityAttestation.objects.filter(
            traveler_id=OuterRef("traveler_id"),
            revocation__isnull=True,
            successors__isnull=True,
            kyc_submission__status="approved",
            attested_at__gte=OuterRef("created_at"),
        )
    )


def open_checks():
    return PayoutIdentityReviewAssignment.objects.filter(
        closed_at__isnull=True
    ).annotate(confirmed=_already_confirmed())


def waiting_rows(user):
    """Open checks assigned to this operator that still need them (the work list)."""

    return open_checks().filter(reviewer=user, confirmed=False)


def identity_checks(request):
    from .console_views import _render

    if not has_admin_permission(request.user, "attest_payout_identity"):
        raise PermissionDenied
    scope = "all" if request.GET.get("scope") == "all" else "mine"
    queryset = open_checks().select_related("traveler", "reviewer", "assigned_by")
    # A check is closed only by its reviewer confirming it, so closed means confirmed.
    closed = PayoutIdentityReviewAssignment.objects.filter(
        closed_at__isnull=False
    ).select_related("traveler", "reviewer", "assigned_by")
    if scope == "mine":
        queryset = queryset.filter(reviewer=request.user)
        closed = closed.filter(reviewer=request.user)
    page = Paginator(
        queryset.order_by("confirmed", "created_at", "pk"), 25
    ).get_page(request.GET.get("page"))

    def row_for(row):
        mine = row.reviewer_id == request.user.pk
        url = ""
        state = ("Confirmed", "ok", "done", f"{day_label(row.closed_at)}, {display_name(row.reviewer)}")
        if row.closed_at is None:
            url = admin_url(request, "admin_console:identity-check-detail",
                            route_kwargs={"reference": row.public_reference},
                            preserve_query=IDENTITY_QUEUE_QUERY)
            if row.confirmed:
                state = ("Already confirmed", "", "done", "")
            elif mine:
                state = ("Waiting for you", "needs", "alert", "")
            else:
                state = (f"With {display_name(row.reviewer)}", "on", "clock", "")
        name = display_name(row.traveler)
        who = (
            lead_cell(name, row.traveler.email, href=url, person=row.traveler)
            if url
            else {**text_cell(name, row.traveler.email, kind="lead"), "person": row.traveler}
        )
        words, tone, icon, note = state
        button = {**text_cell(""), "primary": "", "css": "x"}
        if url and mine and not row.confirmed:
            button = {"kind": "button", "primary": "Confirm the name", "href": url,
                      "secondary": "", "css": "b"}
        return {"cells": (
            who,
            text_cell(when(row.created_at), f"by {display_name(row.assigned_by)}"),
            {**status_cell("", words, note), "tone": tone, "icon": icon},
            button,
        )}

    columns = ("Traveler", "Asked", "State", "Action")
    sections = [{
        "heading": "Waiting",
        "table": build_table(columns, [row_for(row) for row in page.object_list]),
        "empty_title": "No identity checks are waiting on you."
        if scope == "mine" else "No identity checks are open.",
        "empty_text": "Finance asks for one when a Traveler's payout method cannot be decided without it.",
        "pager": True,
    }]
    recent = list(closed.order_by("-closed_at", "-pk")[:10]) if page.number == 1 else []
    if recent:
        sections.append({
            "heading": "Decided",
            "table": build_table(columns, [row_for(row) for row in recent]),
        })
    next_url = ""
    done = request.GET.get("done", "")
    from uuid import UUID
    try:
        done = UUID(done)
    except (ValueError, TypeError, AttributeError):
        done = None
    if done and PayoutIdentityReviewAssignment.objects.filter(
        public_reference=done, reviewer=request.user, closed_at__isnull=False
    ).exists():
        next_reference = waiting_rows(request.user).exclude(traveler=request.user).exclude(
            public_reference=done
        ).order_by("created_at", "pk").values_list("public_reference", flat=True).first()
        if next_reference:
            next_url = admin_url(request, "admin_console:identity-check-detail",
                                 route_kwargs={"reference": next_reference},
                                 preserve_query=IDENTITY_QUEUE_QUERY)
    mine_count = waiting_rows(request.user).count()
    return _render(
        request,
        "admin/console/queue.html",
        {
            "title": "IDs and tickets",
            "description": "Finance cannot approve a dinar payout method until the legal name "
                           "is confirmed from the ID.",
            "tabs": [
                {"label": "Asked of you", "count": mine_count, "current": scope == "mine",
                 "url": "?scope=mine"},
                {"label": "All open", "count": open_checks().filter(confirmed=False).count(),
                 "current": scope == "all", "url": "?scope=all"},
            ],
            "tabs_class": "seg",
            "list_css": "care-list four",
            "sections": sections,
            "page_obj": page,
            "next_url": next_url,
        },
    )


@sensitive_post_parameters("__ALL__")
@sensitive_variables()
def identity_check_detail(request, reference):
    from .console_views import _render, kyc_evidence_slots

    if not has_admin_permission(request.user, "attest_payout_identity"):
        raise PermissionDenied
    assignment = (
        open_checks()
        .select_related("traveler", "reviewer", "assigned_by", "kyc_submission")
        .filter(public_reference=reference)
        .first()
    )
    if assignment is None:
        raise Http404
    is_mine = assignment.reviewer_id == request.user.pk
    own_case = assignment.traveler_id == request.user.pk
    submission = assignment.kyc_submission
    usable = submission.status == "approved" and not (
        submission.expires_at and submission.expires_at <= timezone.now()
    )
    if request.method == "POST":
        if own_case or assignment.confirmed or not usable:
            raise PermissionDenied("This identity check is no longer available for you to confirm.")
        if not is_mine:
            raise PermissionDenied("Only the assigned reviewer can confirm this identity.")
        try:
            attest_identity(
                actor=request.user,
                assignment_reference=assignment.public_reference,
                **identity_form_values(request.POST),
            )
        except (ValidationError, PermissionDenied, PayoutIdentityReviewAssignment.DoesNotExist) as exc:
            raw = " ".join(getattr(exc, "messages", None) or []).strip()
            detail = REFUSALS.get(raw, "Check the assignment and approved ID, then try again.")
            messages.error(request, f"The identity check was not recorded. {detail}")
        else:
            messages.success(
                request,
                f"Identity confirmed for {display_name(assignment.traveler)}. Finance "
                "can now approve or reject their payout method.",
            )
            response = admin_redirect(request, "admin_console:identity-checks",
                                      preserve_query=IDENTITY_QUEUE_QUERY)
            response["Location"] += ("&" if "?" in response["Location"] else "?") + f"done={assignment.public_reference}"
            return response

    documents, unavailable = ([], False)
    if (is_mine and not own_case and not assignment.confirmed and usable
            and has_admin_permission(request.user, "view_kyc")
            and has_admin_permission(request.user, "view_evidence")):
        documents, unavailable = kyc_evidence_slots(
            submission, user=request.user, request=request
        )
    documents_deleted = bool(documents) and documents[0]["deleted"]
    waiting_method = (
        reviewable_methods()
        .filter(traveler_id=assignment.traveler_id, bucket="waiting")
        .select_related("current_version__dzd_profile_revision")
        .first()
    )
    review_url = ""
    if waiting_method is not None and has_admin_permission(
        request.user, "review_payout_profiles"
    ):
        review_url = reverse(
            "admin_console:payout-review-detail",
            args=(waiting_method.current_version.dzd_profile_revision.public_reference,),
        )
    name = display_name(assignment.traveler)
    traveler_href = (
        person_href(assignment.traveler_id, source="identity-checks", tab="identity")
        if may_open_people(request.user)
        else ""
    )
    document = submission.get_document_type_display()
    approved = date_format(timezone.localtime(submission.reviewed_at), "j M Y") if submission.reviewed_at else ""
    return _render(
        request,
        "admin/console/identity_check_detail.html",
        {
            # The ID and the form are shown only to the reviewer who can still confirm it.
            "offered": is_mine and usable and not (own_case or assignment.confirmed),
            "title": f"Confirm {name}’s legal name",
            "check": {
                "traveler": name,
                "email": assignment.traveler.email,
                "reviewer": display_name(assignment.reviewer),
                "assigned_by": display_name(assignment.assigned_by),
                "assigned_at": assignment.created_at,
                "confirmed": assignment.confirmed,
                "is_mine": is_mine,
                "own_case": own_case,
                "submission": submission,
                "submission_usable": usable,
                "kyc_url": (
                    reverse("admin_console:kyc-detail", args=(submission.pk,))
                    if has_admin_permission(request.user, "view_kyc")
                    else ""
                ),
            },
            "documents": documents,
            "documents_unavailable": unavailable,
            "documents_deleted": documents_deleted,
            "review_url": review_url,
            "queue_url": admin_url(request, "admin_console:identity-checks",
                                   preserve_query=IDENTITY_QUEUE_QUERY),
            "linked": [
                {**person_item(request, assignment.traveler, "Traveler"), "url": traveler_href},
                record_item(
                    request, "view_kyc", "id", "ID check",
                    f"{document}, approved {approved}" if approved else document,
                    "kyc-detail", submission.pk,
                ),
            ],
        },
    )
