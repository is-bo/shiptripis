"""Functional H4 console, delegating every financial decision to domain services.

H4.1 changed how this screen reads and how it refuses, and changed nothing about
what it may do. Every command still goes to `apps.finance.payout_manual`, every
gate is still evaluated inside that transaction, and no control here can settle
a payout that the domain would not settle. What was added is the operator's half
of the contract: the destination and the exact amount presented so they cannot
be transcribed wrongly, the reason an action is impossible shown before it is
attempted rather than after, and a refusal that says which condition failed
instead of listing all of them.
"""

from django.core.exceptions import PermissionDenied, ValidationError
from django.http import Http404, HttpResponse
from django.contrib import messages
from django.views.decorators.debug import sensitive_post_parameters, sensitive_variables

from apps.finance import payout_manual
from apps.finance.providers import ProviderConfigurationInvalid
from apps.finance.payout_profiles import require_capabilities
from apps.finance.payout_manual_profiles import reveal_profile, review_profile
from apps.finance.payout_evidence import upload_evidence, read_evidence
from apps.finance.payout_evidence_retention import EvidenceExpired
from apps.core.templatetags.console import day_label, parcel_icon, when
from apps.parcels.projection import parcel_title
from .console_manual_presenter import checks_of, manual_payout_for_view, manual_view, progress_of
from .console_presenters import request_route_nodes
from .console_records import next_step, person_item, record_item
from .console_two_step import fresh_code_url, require_fresh_two_step, take_kept_form
from .permissions import has_all_admin_permissions
from .two_step import fresh_two_step
from .utils import admin_redirect, admin_url, bounded_query_text, positive_page


ACTION_FRAGMENTS = {
    "review": "st-proof-head",
    "prepare": "st-transfer-head",
    "begin": "st-transfer-head",
    "release": "st-transfer-head",
    "receipt": "st-receipts-head",
    "hold": "st-holds-head",
    "clear_hold": "st-holds-head",
    "cancel_unsent": "st-timeline-head",
    "record_returned": "st-timeline-head",
    "take_over": "st-transfer-head",
    "use_new_details": "st-transfer-head",
}

ACTION_SUCCESS = {
    "review": "Payout profile evidence approved. Continue with the manual transfer workflow.",
    "prepare": "Transfer instruction claimed. Continue in the Execution section.",
    "begin": "Transfer started. Record the bank receipt before leaving this payout.",
    "release": "Transfer claim released. This payout is available to the queue again.",
    "receipt": "Transfer evidence recorded. Review the append-only Receipts section.",
    "hold": "Financial hold placed. Review the Holds section before continuing.",
    "clear_hold": "Financial hold released. Review the Holds section before continuing.",
    "cancel_unsent": (
        "Unsent payout cancelled. The attempt was cancelled and the funding "
        "released. The payout is back in the queue. The traveler is still owed "
        "this money, and paying it later needs a new instruction."
    ),
    "record_returned": (
        "Bank return recorded. The attempt ended, the funding was released, and "
        "the payout is back in the queue. The traveler has been told to check "
        "their bank details and is still owed this money."
    ),
    "take_over": (
        "You took over this payout. You are now the operator of this instruction."
    ),
    "use_new_details": (
        "This payout now goes to the new bank details. Claim it to send the money."
    ),
}


def _cohort_rules():
    from .finance_operations import DZD_COHORTS
    from .finance_dashboard_labels import MODES

    return {"cohort": frozenset(key for key, *_ in DZD_COHORTS), "mode": frozenset(MODES)}


def _return_rules():
    from apps.finance.models import Payout

    return {
        **_cohort_rules(),
        "q": bounded_query_text,
        "status": frozenset(Payout.Status.values),
        "page": positive_page,
        "attention": {"1"},
        "unresolved": {"1"},
    }


def _queue_return(request):
    """Return to the validated DZD cohort or filtered payout register."""

    from .finance_operations import DZD_COHORTS

    cohort = request.GET.get("cohort", "")
    if cohort not in {key for key, *_ in DZD_COHORTS}:
        return {
            "url": admin_url(
                request, "admin_console:payouts", preserve_query=_return_rules()
            ),
            "label": "Payouts",
            "is_register": True,
        }
    label = next(row[1] for row in DZD_COHORTS if row[0] == cohort)
    return {
        "url": admin_url(
            request,
            "admin_console:finance-dzd",
            preserve_query=_cohort_rules(),
        ),
        "label": label,
    }


def _section_url(request, payout, fragment):
    return admin_url(
        request,
        "admin_console:payout-detail",
        route_kwargs={"pk": payout.pk},
        preserve_query=_return_rules(),
        fragment=fragment,
    )


#: What each command is called when it is refused. The domain's own sentence is
#: appended to this, because "Prepare transfer was refused" and "An operator
#: already owns this instruction" answer different halves of the question.
ACTION_LABELS = {
    "reveal": "Revealing the payout destination",
    "proof": "Opening the crossed cheque",
    "review": "Approving the payout profile",
    "prepare": "Claiming this payout",
    "begin": "Starting the transfer",
    "release": "Releasing the claim",
    "receipt": "Recording the transfer receipt",
    "hold": "Opening a hold",
    "clear_hold": "Releasing the hold",
    "cancel_unsent": "Cancelling the unsent payout",
    "record_returned": "Recording the bank return",
    "take_over": "Taking over this payout",
    "use_new_details": "Using the new bank details",
}

#: The console never renders a raw exception. Where a refusal is one of these
#: known conditions, the operator gets the sentence that tells them what to do
#: about it; anything else falls back to the domain's own authored message,
#: which is a fixed English string and never carries provider or stack detail.
REFUSALS = {
    "An operator already owns this instruction.": (
        "Another operator has already claimed this payout. Reload the page to "
        "see who owns it."
    ),
    "Instruction revision conflict.": (
        "This payout changed while the page was open. Reload and try again — "
        "nothing was claimed."
    ),
    "Only the claiming operator may execute this instruction.": (
        "This instruction belongs to the operator who claimed it. You cannot "
        "act on it."
    ),
    "Committed instructions require recovery review.": (
        "The transfer is already committed and cannot be released. If no money "
        "left Wassla’s account, use Cancel unsent payout instead; opening a hold "
        "blocks cancellation."
    ),
    "Delivery, protection or hold gate prevents progression.": (
        "A hold, an active dispute or the protection period is stopping this "
        "payout. The blockers are listed above."
    ),
    "Reviewed profile and crossed cheque are required.": (
        "The frozen payout profile has no current approval. Review the crossed "
        "cheque first."
    ),
    "Reviewed profile and bank document are required.": (
        "The frozen payout profile has no current approval. Review the bank "
        "document first."
    ),
    "This submission has been replaced by a newer profile revision.": (
        "This payout profile revision has been replaced by a newer submission. "
        "Review the current submission instead."
    ),
    "A valid JPEG, PNG or WebP image or PDF document is required.": (
        "That file was not accepted. Upload a JPEG, PNG or WebP image, or a PDF "
        "bank document under 8 MB."
    ),
    "Transfer evidence and explicit confirmation are required.": (
        "Attach the transfer receipt and tick the attestation before recording "
        "evidence."
    ),
    "A valid JPEG, PNG or WebP image is required.": (
        "That file was not accepted. Upload a JPEG, PNG or WebP image of the "
        "receipt, under 8 MB."
    ),
    "Evidence image exceeds the size limit.": (
        "That file is too large. The receipt must be under 8 MB."
    ),
    "Upload new evidence for a changed settlement attestation.": (
        "This receipt is already recorded with a different attestation. Upload "
        "a new receipt to correct it — recorded evidence is never replaced."
    ),
    "Settlement replay conflicts with recorded evidence.": (
        "This payout is already settled against different evidence. Nothing was "
        "changed."
    ),
    "Manual DZD execution is disabled.": (
        "Manual DZD execution is switched off in this environment. No transfer "
        "can be prepared or recorded."
    ),
    "Explicit attestation that no money left the bank is required.": (
        "Tick the attestation that you verified no money left Wassla’s account."
    ),
    "You cannot decide a case about your own account.": (
        "This payout is on your own account. A different Finance operator must "
        "handle it."
    ),
    "A finance hold prevents cancellation.": (
        "A Finance hold is stopping this payout. Release the hold before "
        "cancelling."
    ),
    "A dispute or hold prevents cancellation.": (
        "An active dispute is stopping this payout. It cannot be cancelled "
        "until the dispute is resolved."
    ),
    "Payout state prevents cancellation.": (
        "This payout's current state does not allow cancellation. Reload the "
        "page to see its state."
    ),
    "Cancellation replay conflicts with the recorded reason.": (
        "This payout was already cancelled with a different reason. Nothing was "
        "changed."
    ),
    "Payout settlement ledger is missing or inconsistent.": (
        "The recorded settlement ledger does not match this payout, so it cannot "
        "be reversed safely. Nothing was changed."
    ),
    "A versioned manual payout in this payment environment is required.": (
        "This payout does not belong to the active payment environment. Nothing "
        "was changed."
    ),
    "Enter a reason of 1 to 500 characters for releasing this claim.": (
        "Enter a reason of 1 to 500 characters before giving this payout back."
    ),
    "Explicit attestation that the full amount is back in Wassla's bank account is required.": (
        "Tick the attestation that the full amount is back in Wassla’s bank "
        "account. If less came back, put a hold on this payout instead."
    ),
    "A bank return document is required.": (
        "Attach the bank document showing the money came back."
    ),
    "Stored bank return document is required.": (
        "Attach a bank return document uploaded by you before recording the return."
    ),
    "Bank return document has already been used.": (
        "That bank return document was already used. Upload a new document for "
        "this return."
    ),
    "A finance hold prevents recording a bank return.": (
        "A Finance hold is stopping this payout. Release the hold before "
        "recording a bank return."
    ),
    "A dispute or hold prevents recording a bank return.": (
        "An active dispute is stopping this payout. It cannot record a bank "
        "return until the dispute is resolved."
    ),
    "Payout state prevents recording a bank return.": (
        "A bank return can only be recorded after the transfer was marked sent "
        "or paid. Reload the page to see its state."
    ),
    "Return replay conflicts with the recorded reason.": (
        "This return was already recorded with a different reason. Nothing was "
        "changed."
    ),
    "Return replay conflicts with the recorded evidence.": (
        "This return was already recorded with a different bank document. Nothing "
        "was changed."
    ),
    "Explicit attestation that you checked Wassla's bank account is required.": (
        "Tick the attestation that you checked Wassla’s bank account to see if "
        "this transfer was already sent."
    ),
    "You already own this instruction.": (
        "You are already the operator of this payout."
    ),
    "Corrected bank details must be used first.": (
        "The bank sent this payout back and the traveler has given new bank "
        "details since. Use the new details before you claim it."
    ),
    "Payout state prevents handover.": (
        "This payout does not have a live claim to take over. Reload the page to "
        "see its state."
    ),
    "Handover replay conflicts with the recorded reason.": (
        "You already took over this payout with a different reason. Nothing was "
        "changed."
    ),
}


def _refuse(request, action, exc):
    """One refusal, named, without leaking anything the operator may not see."""

    raw = " ".join(getattr(exc, "messages", None) or [str(exc)]).strip()
    detail = REFUSALS.get(raw, raw)
    label = ACTION_LABELS.get(action, "The action")
    messages.error(request, f"{label} was refused. {detail}")


def release_hold(request, payout):
    """Release the hold posted from a payout page (manual or Stripe)."""

    from apps.finance.payout_domain import active_holds, clear_hold

    # A provider dispute's hold sits on the Deal or a source capture.
    hold = active_holds(payout).filter(pk=int(request.POST.get("hold_id", "-1"))).first()
    if not hold:
        raise ValidationError("Hold does not belong to this payout.")
    clear_hold(
        actor=request.user,
        payout_id=payout.pk,
        hold_id=hold.pk,
        expected_generation=int(request.POST.get("generation", "-1")),
        reason=request.POST.get("reason", ""),
    )


def _evidence_response(body, mime):
    response = HttpResponse(body, content_type=mime)
    response["Cache-Control"] = "no-store, private"
    response["X-Content-Type-Options"] = "nosniff"
    response["Content-Disposition"] = 'inline; filename="payout-evidence"'
    response["Referrer-Policy"] = "no-referrer"
    return response


def _scoped_evidence(payout, reference):
    """Resolve one evidence reference *belonging to this payout*, or nothing.

    The console never reads an arbitrary reference. A payout may show its own
    bank document / crossed cheque, a transfer receipt recorded against one of
    its own attempts, or a bank return document attached to one of its own
    return events. Anything else is somebody else's evidence and is a 404 here
    regardless of the operator's capabilities.
    """

    from apps.finance.models import ManualPayoutReceipt, PayoutEvent

    version = (
        payout.active_instruction_version
        if payout.active_instruction_version_id
        else None
    )
    profile = version.dzd_profile_revision if version else None
    if (
        profile
        and profile.evidence_id
        and str(profile.evidence.public_reference) == str(reference)
    ):
        return profile.evidence
    receipt = (
        ManualPayoutReceipt.objects.filter(
            attempt__payout=payout, evidence__public_reference=reference
        )
        .select_related("evidence")
        .first()
    )
    if receipt:
        return receipt.evidence
    event = (
        PayoutEvent.objects.filter(
            payout=payout,
            evidence__public_reference=reference,
            evidence__purpose="return_evidence",
        )
        .select_related("evidence")
        .first()
    )
    return event.evidence if event else None


@sensitive_variables()
def manual_evidence(request, payout, reference):
    """Serve one payout document to an authorized operator, and audit the open.

    A GET rather than a POST because the image has to be reachable from an
    ``<img>`` and from a plain new tab when scripting is off. It is still not a
    shareable URL: it is session-authenticated, capability-gated, no-store, and
    scoped to this payout's own evidence. No storage URL is ever emitted.
    """

    from apps.core.storage import StorageNotConfigured
    from botocore.exceptions import BotoCoreError, ClientError

    require_capabilities(
        request.user, "view_payouts", "view_payout_sensitive", "view_payout_evidence"
    )
    evidence = _scoped_evidence(payout, reference)
    if evidence is None:
        raise Http404
    try:
        body, mime = read_evidence(
            actor=request.user, reference=evidence.public_reference
        )
    except EvidenceExpired as exc:
        return HttpResponse(
            exc.message,
            content_type="text/plain; charset=utf-8",
            status=410,
            headers={"Cache-Control": "no-store, private"},
        )
    except (StorageNotConfigured, BotoCoreError, ClientError, ValidationError):
        return HttpResponse(
            "Private payout evidence is temporarily unavailable.",
            content_type="text/plain; charset=utf-8",
            status=503,
            headers={"Cache-Control": "no-store, private"},
        )
    return _evidence_response(body, mime)


@sensitive_post_parameters("__ALL__")
@sensitive_variables()
def manual_detail(request, payout):
    from .console_views import _finance_can_act, _render, _require_finance_mode
    from apps.core.storage import StorageNotConfigured
    from botocore.exceptions import BotoCoreError, ClientError

    require_capabilities(
        request.user, "view_payouts", "view_payout_sensitive", "view_payout_evidence"
    )
    payout_id = payout.pk
    if request.method == "POST":
        _require_finance_mode(request, payout.provider_mode)
    payout = manual_payout_for_view(payout_id)
    profile = (
        payout.active_instruction_version.dzd_profile_revision
        if payout.active_instruction_version_id
        else None
    )
    revealed = None
    action = ""
    if request.method == "POST":
        action = request.POST.get("action")
        if action in ("cancel_unsent", "record_returned", "take_over"):
            if not has_all_admin_permissions(
                request.user, "retry_payouts", "cancel_manual_payouts"
            ):
                raise PermissionDenied("Payout capability required.")
            section, keep = {
                "cancel_unsent": ("st-cancel-head", ("reason",)),
                "record_returned": ("st-return-head", ("action", "reason")),
                "take_over": ("st-handover-head", ("action", "reason")),
            }[action]
            back = _section_url(request, payout, section)
            # Only the reason (and action for non-cancel forms): ticks and files are never kept.
            if (refused := require_fresh_two_step(request, back, keep=keep)) is not None:
                return refused
        try:
            if action == "reveal" and profile:
                revealed = reveal_profile(
                    actor=request.user,
                    reference=profile.public_reference,
                    reason=request.POST.get("reason", ""),
                )
            elif action == "proof" and profile and profile.evidence_id:
                body, mime = read_evidence(
                    actor=request.user, reference=profile.evidence.public_reference
                )
                return _evidence_response(body, mime)
            elif action == "review" and profile:
                review_profile(
                    actor=request.user,
                    reference=profile.public_reference,
                    approve=True,
                    accept_name_difference=request.POST.get("accept_name_difference")
                    == "on",
                )
            elif action == "view_receipt":
                evidence = _scoped_evidence(
                    payout, request.POST.get("evidence_reference")
                )
                if evidence is None:
                    raise ValidationError("Receipt does not belong to this payout.")
                body, mime = read_evidence(
                    actor=request.user, reference=evidence.public_reference
                )
                return _evidence_response(body, mime)
            elif action == "prepare":
                payout_manual.prepare(
                    actor=request.user,
                    payout_id=payout.pk,
                    expected_state_version=int(request.POST.get("state_version", "-1")),
                )
            elif action == "use_new_details":
                payout_manual.use_new_details(
                    actor=request.user,
                    payout_id=payout.pk,
                    expected_state_version=int(request.POST.get("state_version", "-1")),
                )
            elif action == "begin":
                payout_manual.begin(
                    actor=request.user,
                    payout_id=payout.pk,
                    sequence=int(request.POST.get("sequence", "-1")),
                )
            elif action == "release":
                payout_manual.release(
                    actor=request.user,
                    payout_id=payout.pk,
                    sequence=int(request.POST.get("sequence", "-1")),
                    reason=request.POST.get("reason", ""),
                )
            elif action == "receipt":
                if (
                    "receipt" not in request.FILES
                    or request.POST.get("confirmed") != "on"
                ):
                    raise ValidationError(
                        "Transfer evidence and explicit confirmation are required."
                    )
                evidence = upload_evidence(
                    actor=request.user,
                    upload=request.FILES["receipt"],
                    purpose="transfer_receipt",
                )
                payout_manual.confirm(
                    actor=request.user,
                    payout_id=payout.pk,
                    sequence=int(request.POST.get("sequence", "-1")),
                    evidence_reference=evidence.public_reference,
                    confirmed=True,
                    settled=request.POST.get("settled") == "on",
                )
            elif action == "hold":
                from apps.finance.payout_domain import open_hold

                open_hold(
                    actor=request.user,
                    payout_id=payout.pk,
                    kind="manual",
                    reason_code="manual_transfer_review",
                    source_reference=f"manual:{payout.pk}:{payout.state_version}",
                )
            elif action == "clear_hold":
                release_hold(request, payout)
            elif action == "cancel_unsent":
                payout_manual.cancel_unsent(
                    request=request,
                    payout_id=payout.pk,
                    expected_state_version=int(request.POST.get("state_version", "-1")),
                    sequence=int(request.POST.get("sequence", "-1")),
                    reason=request.POST.get("reason", ""),
                    unsent=request.POST.get("unsent") == "on",
                )
            elif action == "record_returned":
                reason = request.POST.get("reason", "")
                if request.POST.get("returned") != "on":
                    raise ValidationError(
                        "Explicit attestation that the full amount is back in Wassla's bank account is required."
                    )
                if not 1 <= len(reason.strip()) <= 500:
                    raise ValidationError(
                        "Enter a reason of 1 to 500 characters for recording this bank return."
                    )
                if "return_evidence" not in request.FILES:
                    raise ValidationError("A bank return document is required.")
                evidence = upload_evidence(
                    actor=request.user,
                    upload=request.FILES["return_evidence"],
                    purpose="return_evidence",
                )
                payout_manual.record_returned(
                    request=request,
                    payout_id=payout.pk,
                    expected_state_version=int(request.POST.get("state_version", "-1")),
                    sequence=int(request.POST.get("sequence", "-1")),
                    reason=reason,
                    evidence_reference=evidence.public_reference,
                    returned=True,
                )
            elif action == "take_over":
                payout_manual.take_over(
                    request=request,
                    payout_id=payout.pk,
                    sequence=int(request.POST.get("sequence", "-1")),
                    expected_state_version=int(request.POST.get("state_version", "-1")),
                    reason=request.POST.get("reason", ""),
                    checked=request.POST.get("checked") == "on",
                )
            else:
                raise ValidationError("Unknown manual payout action.")
            if action != "reveal":
                messages.success(request, ACTION_SUCCESS[action])
                return admin_redirect(
                    request,
                    "admin_console:payout-detail",
                    route_kwargs={"pk": payout.pk},
                    fragment=ACTION_FRAGMENTS[action],
                    preserve_query=_return_rules(),
                )
        except (StorageNotConfigured, BotoCoreError, ClientError):
            messages.error(
                request,
                "Private payout evidence storage is unavailable. The payout is "
                "intact; nothing was recorded. Try again shortly.",
            )
        except ValueError:
            messages.error(
                request,
                "That request was malformed and was not applied. Reload the page "
                "and try again.",
            )
        except (ValidationError, PermissionDenied, ProviderConfigurationInvalid) as exc:
            _refuse(request, action, exc)
        # Write services reload and lock authoritative rows independently.
        # Rebuild the read graph afterwards so this same response never renders
        # stale attempts, events, holds, reviews, or payout state.
        payout = manual_payout_for_view(payout_id)
    view = manual_view(payout, user=request.user, revealed=revealed)
    read_only = not _finance_can_act(request, payout.provider_mode)
    if read_only:
        view["may"] = {key: False for key in view["may"]}
        view["cancel"]["may"] = False
        view["returned"]["may"] = False
        view["handover"]["may"] = False
        for hold in view["holds"]:
            hold["releasable"] = False
    cancel_code_url = return_code_url = handover_code_url = None
    cancel_kept = return_kept = handover_kept = None
    if view["cancel"]["may"] or view["returned"]["may"] or view["handover"]["may"]:
        # Reading the page never asks for a code; only privileged forms need one.
        if fresh_two_step(request):
            kept = take_kept_form(request)
            if kept is not None:
                kept_action = kept.get("action", "cancel_unsent")
                if kept_action == "record_returned" and view["returned"]["may"]:
                    return_kept = kept
                elif kept_action == "take_over" and view["handover"]["may"]:
                    handover_kept = kept
                elif kept_action == "cancel_unsent" and view["cancel"]["may"]:
                    cancel_kept = kept
        else:
            if view["cancel"]["may"]:
                cancel_code_url = fresh_code_url(
                    _section_url(request, payout, "st-cancel-head")
                )
            if view["returned"]["may"]:
                return_code_url = fresh_code_url(
                    _section_url(request, payout, "st-return-head")
                )
            if view["handover"]["may"]:
                handover_code_url = fresh_code_url(
                    _section_url(request, payout, "st-handover-head")
                )
    view["progress"] = progress_of(view)
    view["checks"] = checks_of(view) if payout.status not in ("paid", "cancelled") else []
    view["all_passed"] = not view["blockers"] and all(row["ok"] for row in view["checks"])
    queue = _queue_return(request)
    parcel = payout.deal.delivery_request
    name = view["traveler"]["name"]
    first = name.split(" ")[0]
    detail_url = admin_url(
        request,
        "admin_console:payout-detail",
        route_kwargs={"pk": payout.pk},
        preserve_query=_return_rules(),
    )
    sep = "&" if "?" in detail_url else "?"
    cancel_ask_url = f"{detail_url}{sep}ask=cancel"
    return_ask_url = f"{detail_url}{sep}ask=return"
    handover_ask_url = f"{detail_url}{sep}ask=handover"
    ask = None
    ask_kind = ""
    asked = request.GET.get("ask")
    # The question opens by its link, after a refused answer, and on the way back
    # from the two-step code (what was typed is read once, so it must show).
    if (
        view["cancel"]["may"]
        and not cancel_code_url
        and (action == "cancel_unsent" or cancel_kept or asked == "cancel")
    ):
        ask_kind = "cancel"
        ask = {
            "title": "Cancel this unsent payout?",
            "text": f"Only if the money never left the bank. {first} is still owed it.",
            "body": "admin/console/_payout_cancel.html",
            "submit": "Cancel unsent payout",
            "danger": True,
            "once": True,
            "cancel_url": _section_url(request, payout, "st-cancel-head"),
        }
    elif (
        view["returned"]["may"]
        and not return_code_url
        and (action == "record_returned" or return_kept or asked == "return")
    ):
        ask_kind = "return"
        ask = {
            "title": "Record that the bank sent the money back?",
            "text": (
                f"Only if the full {view['amounts']['send_text']} came back to "
                f"Wassla’s bank account. {first} is still owed it."
            ),
            "body": "admin/console/_payout_return.html",
            "submit": "Record bank return",
            "danger": True,
            "multipart": True,
            "once": True,
            "cancel_url": _section_url(request, payout, "st-return-head"),
        }
    elif (
        view["handover"]["may"]
        and not handover_code_url
        and (action == "take_over" or handover_kept or asked == "handover")
    ):
        ask_kind = "handover"
        ask = {
            "title": "Take over this payout?",
            "text": (
                f"You will become the operator of instruction "
                f"#{view['handover']['sequence']} instead of {view['claim']['operator']}."
            ),
            "body": "admin/console/_payout_handover.html",
            "submit": "Take over this payout",
            "once": True,
            "cancel_url": _section_url(request, payout, "st-handover-head"),
        }
    response = _render(
        request,
        "admin/console/manual_payout.html",
        {
            "title": f"{view['amounts']['send_text']} to {name}",
            "manual": view,
            "first": first,
            "parcel_title": parcel_title(parcel),
            "route_nodes": request_route_nodes(parcel),
            "linked": _linked(request, payout, view),
            "next": _paid_next(view, first) if payout.status == "paid" else None,
            "payment_environment": payout.provider_mode,
            "read_only": read_only,
            "revealed": revealed,
            "queue": queue,
            "cancel_code_url": cancel_code_url,
            "cancel_kept": cancel_kept,
            "cancel_ask_url": cancel_ask_url,
            "return_code_url": return_code_url,
            "return_kept": return_kept,
            "return_ask_url": return_ask_url,
            "handover_code_url": handover_code_url,
            "handover_kept": handover_kept,
            "handover_ask_url": handover_ask_url,
            "ask_kind": ask_kind,
            "ask": ask,
        },
    )
    response["Cache-Control"] = "no-store, private"
    return response


def _linked(request, payout, view) -> list[dict]:
    """The traveler, the delivery and the payout method this money goes to."""

    parcel = payout.deal.delivery_request
    confirmed = payout.deal.delivery_confirmed_at
    rows = [
        person_item(request, payout.traveler, "Traveler", "payouts"),
        record_item(
            request, "view_deals", parcel_icon(parcel), "Delivery",
            f"{parcel_title(parcel)}, received {day_label(confirmed)}" if confirmed else parcel_title(parcel),
            "deal-detail", payout.deal_id,
        ),
    ]
    destination = view["destination"]
    if destination["present"]:
        kind = "Bank account" if destination["is_eur"] else "Algerian CCP"
        rows.append(
            record_item(
                request, "review_payout_profiles", "bank", "Payout method",
                f"{kind}, version {destination['version_sequence']}",
                "payout-review-detail", destination["profile_reference"],
            )
        )
    return rows


def _paid_next(view, first) -> dict:
    done = next((row for row in view["receipts"] if row["completed_attested"]), None)
    text = "Settlement is recorded against the ledger."
    if done:
        text = (
            f"{done['operator']} recorded that the transfer of {view['amounts']['send_text']} "
            f"is complete ({when(done['recorded_at'])}). {text}"
        )
    return next_step("done", f"Wassla no longer owes {first} this money", text, waiting=True)
