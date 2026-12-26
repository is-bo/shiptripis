"""Read-only presentation of one manual payout (DZD or EUR).

This module answers exactly one question for the operator in front of the
screen: *what do I do about this payout right now, and what must be true before
I do it*. It decides nothing financial. Every value it returns is either read
straight from a committed row or derived from rows by pure arithmetic, and the
backend refuses anything the screen is wrong about — H4's gate, not this file,
is what stops a transfer.

Three rules hold everywhere below.

**Nothing sensitive is projected.** The CCP number, the CCP key and the RIP
leave the database only through `reveal_profile`, which is separately
capability-gated and audited. What this module knows about a destination is a
last-four mask and a public reference.

**A state is a sentence, not an enum.** ``sent`` and ``paid`` mean different
things to a Finance operator — one says the operator attests money left the
bank, the other says Wassla's own settlement completed — so they never share
a label, a tone or a chip.

**A blocked action is absent or disabled, never merely rejected.** The gate
still runs server-side; this only means the operator finds out before clicking
rather than after.
"""

from __future__ import annotations

from django.conf import settings
from django.db.models import Prefetch, Q
from django.utils import timezone

from apps.disputes.models import Dispute
from apps.finance.models import (
    PaymentOrder,
    Payout,
    PayoutAttempt,
    PayoutEvent,
    PayoutInstructionAmendment,
    PayoutProfileReview,
    ProviderDispute,
)
from apps.finance.payout_domain import BAN_HOLD, active_holds
from apps.finance.payout_provider_events import (
    closed_dispute_hold,
    has_unresolved_reversal_event,
)
from apps.finance.payout_evidence import (
    BANK_DOCUMENT_LABELS,
    CHEQUE_LABELS,
    RECEIPT_LABELS,
)
from apps.finance.payout_manual import CORRECTED_REASON, details_after_return, sent_back
from apps.finance.payout_manual_profiles import approved_profile
from apps.finance.payout_setup_reconciliation import (
    INITIAL_SETUP_REASON,
    SETTLEMENT_BASES,
    UNAPPROVED_CORRECTION_REASON,
)
from apps.core.admin_display import format_eur
from apps.core.console_icons import FLAGS
from apps.core.templatetags.console import when
from apps.parcels import tracking
from .permissions import has_admin_permission
from .console_presenters import age_label, format_minor_amount


def manual_payout_for_view(payout_id):
    """One request-scoped graph containing every manual-detail relation.

    The write services still reload and lock their own rows.  This projection
    is read-only presentation data and intentionally carries no decrypted
    destination value.
    """

    active_reviews = PayoutProfileReview.objects.select_related(
        "reviewer",
        "identity_attestation__kyc_submission",
        "identity_attestation__revocation",
    ).prefetch_related("identity_attestation__successors")
    active_disputes = Dispute.objects.filter(status__in=Dispute.ACTIVE_STATUSES)
    live_balance = (
        PaymentOrder.objects.filter(purpose="deal_balance")
        .exclude(status="cancelled")
        .order_by("-pk")
    )
    return (
        Payout.objects.select_related(
            "traveler",
            "deal__delivery_request__pickup_place__parent",
            "deal__delivery_request__pickup_place__country",
            "deal__delivery_request__delivery_place__parent",
            "deal__delivery_request__delivery_place__country",
            "deal__delivery_request__pickup_location",
            "deal__delivery_request__delivery_location",
            "active_instruction_version__dzd_profile_revision__evidence",
            "active_instruction_version__dzd_profile_revision__method__traveler",
            "active_instruction_version__dzd_profile_revision__method__current_version__dzd_profile_revision",
        )
        .prefetch_related(
            "funding_allocations",
            Prefetch(
                "active_instruction_version__dzd_profile_revision__reviews",
                queryset=active_reviews,
            ),
            Prefetch(
                "attempts",
                queryset=PayoutAttempt.objects.select_related("operator").order_by(
                    "-sequence"
                ),
                to_attr="_view_attempts",
            ),
            Prefetch(
                "events",
                queryset=PayoutEvent.objects.select_related(
                    "actor", "evidence"
                ).order_by("-sequence"),
                to_attr="_view_events",
            ),
            Prefetch(
                "instruction_amendments",
                queryset=PayoutInstructionAmendment.objects.order_by("pk"),
                to_attr="_view_amendments",
            ),
            Prefetch(
                "deal__disputes",
                queryset=active_disputes,
                to_attr="_active_disputes",
            ),
            Prefetch(
                "deal__payment_orders",
                queryset=live_balance,
                to_attr="_balance_orders",
            ),
        )
        .get(pk=payout_id)
    )

#: The operator-facing name for every state this rail can be in, with the
#: sentence that says what it means for the money. Deliberately not
#: `get_status_display()`: that vocabulary is shared with the Stripe rail,
#: where "Sent" means Stripe accepted a transfer rather than "a person went to
#: the bank".
STATE_LABELS: dict[str, tuple[str, str, str]] = {
    "not_eligible": (
        "Protection period",
        "wait",
        "The 48-hour protection window after delivery has not closed yet.",
    ),
    "blocked": (
        "Setup required",
        "attn",
        "Something about the destination or the Deal has to be resolved before "
        "this payout can move.",
    ),
    "frozen": (
        "Frozen by a dispute",
        "bad",
        "An active dispute holds this money. No transfer may be prepared.",
    ),
    "eligible": (
        "Ready to send",
        "wait",
        "Every gate has passed. An operator may claim this payout and prepare "
        "the transfer instruction.",
    ),
    "scheduled": (
        "Claimed, not started",
        "wait",
        "An operator owns the instruction. Nothing has been sent and the "
        "preparation can still be released.",
    ),
    "processing": (
        "Being sent",
        "attn",
        "The instruction is committed. Finance is performing the transfer "
        "outside Wassla and owes a receipt.",
    ),
    "sent": (
        "Sent, not confirmed",
        "info",
        "An operator attested the transfer was sent and attached a receipt. "
        "Wassla has not recorded settlement yet.",
    ),
    "paid": (
        "Paid",
        "ok",
        "Settlement is recorded against the ledger. The obligation is discharged.",
    ),
    "failed": ("Failed", "bad", "The last attempt did not complete."),
    "cancelled": ("Cancelled", "bad", "This payout will not be settled."),
}

#: A payout event, said in operator language. Anything absent falls back to the
#: raw code with underscores opened out, which keeps a future backend reason
#: readable instead of blank.
EVENT_LABELS: dict[str, tuple[str, str]] = {
    "settlement_award": ("Payout obligation created", "The Deal was funded."),
    "funding_snapshot": (
        "Destination and rate frozen",
        "Currency, payout method version and exchange rate were snapshotted at "
        "funding and cannot change for this payout.",
    ),
    "protection_release": (
        "Protection period closed",
        "48 hours passed after delivery confirmation with no active dispute.",
    ),
    "protection_window_expired": (
        "Protection period closed",
        "The protection window expired.",
    ),
    "settlement_eligibility": (
        "Became eligible",
        "Delivery, protection, disputes and funding all cleared.",
    ),
    "payout_release_check": (
        "Release re-checked",
        "The release gate was re-evaluated.",
    ),
    "manual_instruction_created": (
        "Operator claimed the payout",
        "Source funds were reserved and the instruction was written. Nothing "
        "has been sent.",
    ),
    "manual_preparation_released": (
        "Claim released",
        "The uncommitted preparation was handed back and the reservation freed.",
    ),
    "manual_instruction_committed": (
        "Transfer started",
        "The operator committed to performing the external transfer.",
    ),
    "manual_transfer_sent": (
        "Transfer sent",
        "The operator attested the exact transfer was sent and attached a receipt.",
    ),
    "manual_transfer_settled": (
        "Settlement recorded",
        "The receipt was attested complete and the EUR obligation was "
        "discharged in the ledger.",
    ),
    "manual_transfer_cancelled": (
        "Transfer cancelled",
        "Finance attested the transfer never left Wassla's bank account and "
        "cancelled this attempt.",
    ),
    "manual_transfer_returned": (
        "Bank sent the transfer back",
        "Finance recorded a bank return of the full amount with bank proof. "
        "The traveler is still owed this money.",
    ),
    "manual_attempt_handed_over": (
        "Claim handed over",
        "Another Finance operator took over this instruction.",
    ),
    "manual_payout_requeued": (
        "Payout returned to the queue",
        "The traveler is still owed this money. A later payment needs a new "
        "instruction.",
    ),
    "hold_opened": ("Hold opened", "Progression is stopped until it is released."),
    "hold_cleared": ("Hold released", "The hold no longer stops this payout."),
    "instruction_amended": (
        "Instruction amended",
        "An audited pre-commit amendment was applied.",
    ),
    "initial_payout_setup_completed": (
        "Initial payout setup reconciled",
        "The Traveler's first approved payout setup was bound through an audited amendment.",
    ),
    "unapproved_profile_replaced": (
        "Replaced unapproved destination",
        "The never-approved destination was replaced with the Traveler's approved corrected account through an audited amendment.",
    ),
    "dispute_active_at_protection_expiry": (
        "Dispute froze the payout",
        "A dispute was active when the protection window closed.",
    ),
    "dispute_freeze_with_commitment": (
        "Dispute opened after commitment",
        "The money was already committed externally when the dispute arrived.",
    ),
}

#: A hold's machine reason, said plainly. The raw code stays visible as
#: secondary detail so an engineer and an operator are reading the same row.
HOLD_REASONS: dict[str, str] = {
    "manual_transfer_review": "Opened by Finance for correction or recovery review",
    "operation_under_review": "An external operation's outcome is being reviewed",
    "charge_dispute_open": "A card dispute is open on the source payment",
    "external_provider_refund": "A refund was issued outside Wassla on the source payment",
    "unexpected_automatic_payout": "Stripe started an automatic bank payout outside Wassla",
    "unexpected_dashboard_payout": "A bank payout was started outside Wassla",
    "dispute": "A dispute is holding this money",
    "provider_dispute": "The payment provider opened a dispute on the source charge",
    "refund": "A refund against the source payment",
    "fraud": "The traveler's account is banned",
    "compliance": "A compliance review",
    "treasury": "A treasury hold",
}


def hold_disputes_by_ref(holds) -> dict[str, ProviderDispute]:
    """Load the Stripe ProviderDispute row for each provider_dispute hold, in one query."""

    dispute_ids = [
        hold.source_reference.removeprefix("stripe_dispute:")
        for hold in holds
        if hold.kind == "provider_dispute"
        and hold.source_reference.startswith("stripe_dispute:")
    ]
    if not dispute_ids:
        return {}
    return {
        f"stripe_dispute:{row.provider_object_id}": row
        for row in ProviderDispute.objects.filter(
            provider="stripe", provider_object_id__in=dispute_ids
        )
    }


def hold_amount_text(hold, *, disputes_by_ref=None) -> str:
    """Plain-English amount and currency at risk on a hold, or empty string."""

    dispute = (disputes_by_ref or {}).get(hold.source_reference)
    if dispute is not None:
        currency = str(dispute.currency or "").upper()
        stripe_amount = format_minor_amount(dispute.amount_minor, 2, currency)
        eur_cents = (
            dispute.canonical_amount_eur_cents
            if dispute.canonical_amount_eur_cents is not None
            else hold.amount_exposure_eur_cents
        )
        if eur_cents is not None:
            eur_text = format_eur(eur_cents)
            if currency and currency != "EUR":
                return f"{stripe_amount} ({eur_text})"
            return f"{eur_text} ({stripe_amount})" if currency else eur_text
        return stripe_amount
    if hold.provider_amount_minor is not None and hold.provider_currency:
        currency = str(hold.provider_currency).upper()
        return format_minor_amount(hold.provider_amount_minor, 2, currency)
    if hold.amount_exposure_eur_cents is not None and hold.kind in (
        "provider_dispute",
        "refund",
        "compliance",
    ):
        return format_eur(hold.amount_exposure_eur_cents)
    return ""

#: What each block reason actually asks the operator to do.
BLOCK_REASONS: dict[str, tuple[str, str]] = {
    "payout_setup_required": (
        "Traveler payout profile needs review",
        "The frozen destination has no approved crossed-cheque review, so no "
        "transfer may be prepared.",
    ),
    "payout_preference_required": (
        "Traveler has not chosen a payout method",
        "There is no destination to send to.",
    ),
    "fx_snapshot_missing": (
        "No frozen exchange rate",
        "The DZD amount cannot be established without the rate snapshotted at "
        "funding.",
    ),
    "legacy_instruction_required": (
        "Legacy payout, outside this rail",
        "This payout predates versioned instructions and is not settled here.",
    ),
}

#: The review verdict on the frozen profile, as a chip.
REVIEW_STATES: dict[str, tuple[str, str]] = {
    "approved": ("Approved", "ok"),
    "needs_attention": ("Needs attention", "attn"),
    "rejected": ("Rejected", "bad"),
}


def _humanize(code: str) -> str:
    return (code or "").replace("_", " ").capitalize() or "—"


def _person(user) -> str:
    """A safe operator or Traveler name. Never an internal primary key."""

    if user is None:
        return ""
    return user.full_name or user.email or f"Account {user.pk}"


def state_of(payout, *, holds=(), blockers=()) -> dict:
    """The state as an operator experiences it, not as the column stores it.

    A payout under a Finance hold is stored as `eligible` — the hold is a
    separate row, and clearing it returns the payout to exactly where it was.
    That is right for the model and wrong for the chip: a queue that labels a
    held payout "Ready for payout" is telling an operator to go and send money
    that the same page then refuses to send. So a hold, and any other live
    blocker on an otherwise-ready payout, wins the headline.
    """

    label, tone, meaning = STATE_LABELS.get(
        payout.status, (_humanize(payout.status), "mute", "")
    )
    if payout.status in ("eligible", "scheduled", "processing", "sent"):
        if holds:
            return {
                "code": payout.status,
                "label": "On hold",
                "tone": "attn",
                "meaning": "A Finance hold stops this payout. Nothing may be "
                "prepared, committed or recorded until it is released.",
            }
        if blockers:
            return {
                "code": payout.status,
                "label": "Blocked",
                "tone": "attn",
                "meaning": "This payout cannot progress. What is stopping it is "
                "listed below.",
            }
    return {"code": payout.status, "label": label, "tone": tone, "meaning": meaning}


def amounts_of(payout) -> dict:
    """The numbers that must never be mistaken for each other.

    EUR is the obligation. On the DZD rail the rate is frozen evidence and DZD
    is the exact figure the operator types into a banking screen; on the manual
    EUR rail the amount itself is transferred in euros with no conversion.
    """

    rate = payout.fx_rate_micros or 0
    is_eur = payout.payout_currency == "EUR"
    if is_eur:
        minor = payout.payout_amount_minor
        send_text = format_eur(minor)
        send_number = (
            f"{int(minor) // 100}.{int(minor) % 100:02d}" if minor is not None else "—"
        )
        send_copy = send_number
        dzd_text = "—"
        dzd_number = "—"
    else:
        minor = payout.payout_amount_minor
        send_text = format_minor_amount(minor, 0, "DZD")
        send_number = f"{int(minor):,}" if minor is not None else "—"
        send_copy = str(int(minor)) if minor is not None else ""
        dzd_text, dzd_number = send_text, send_number
    return {
        "eur_cents": payout.amount_eur_cents,
        "eur_text": format_eur(payout.amount_eur_cents),
        "rate_micros": rate,
        # Whole DZD per EUR is the way the rate is actually quoted; the
        # fractional part is shown only when the frozen rate has one.
        "rate_text": (
            f"{rate // 1_000_000:,}"
            if rate and rate % 1_000_000 == 0
            else f"{rate / 1_000_000:,.6f}".rstrip("0").rstrip(".")
            if rate
            else "—"
        ),
        "dzd_minor": None if is_eur else payout.payout_amount_minor,
        "dzd_text": dzd_text,
        "dzd_number": dzd_number,
        "send_minor": minor,
        "send_text": send_text,
        "send_number": send_number,
        "send_copy": send_copy,
        "is_eur": is_eur,
        "is_dzd": not is_eur,
        "currency": payout.payout_currency,
        "frozen_at": None if is_eur else payout.fx_snapshot_at,
        "source": "" if is_eur else payout.fx_source,
        "instruction": (
            "Send by international bank transfer in EUR; Wassla pays its sending "
            "fee (SHA)."
            if is_eur
            else ""
        ),
    }


def _latest_review(profile):
    if profile is None:
        return None
    return max(profile.reviews.all(), key=lambda row: row.pk, default=None)


def _setup_followup(current, version):
    if not (current and current.pk != version.pk and current.dzd_profile_revision_id):
        return None
    current_profile = current.dzd_profile_revision
    latest = _latest_review(current_profile)
    return {
        "sequence": current.sequence,
        "status": (
            "Approved; reconciliation required"
            if approved_profile(current_profile)
            else "Awaiting approval"
            if latest is None
            else "Correction required"
            if latest.status == "needs_attention"
            else "Rejected"
            if latest.status == "rejected"
            else "Approval no longer valid"
        ),
    }


def destination_of(payout, profile, version) -> dict:
    """The active destination, masked, with the version it is bound to.

    The Traveler may have replaced their details since this Deal was funded.
    A destination that was ever approved stays bound to that version, so a
    newer revision is reported as context only. A never-approved destination
    moves to the approved newer revision once Finance approves it.
    """

    review = _latest_review(profile)
    review_label, review_tone = REVIEW_STATES.get(
        getattr(review, "status", ""), ("Pending review", "wait")
    )
    newer = None
    setup_followup = None
    replaced = False
    if profile is not None:
        current = profile.method.current_version
        replaced = bool(current and current.dzd_profile_revision_id != profile.pk)
        if replaced:
            never_approved = not any(
                row.status == "approved" for row in profile.reviews.all()
            )
            attempts = getattr(payout, "_view_attempts", None)
            has_attempts = (
                bool(attempts) if attempts is not None else payout.attempts.exists()
            )
            if (
                never_approved
                and not has_attempts
                and payout.block_reason == "payout_setup_required"
                and payout.status in ("blocked", "not_eligible")
                and payout.method_version_id == version.pk
            ):
                setup_followup = _setup_followup(current, version)
            else:
                newer = {
                    "sequence": current.sequence,
                    "submitted_at": getattr(
                        current.dzd_profile_revision, "submitted_at", None
                    ),
                }
    elif version and payout.block_reason == "payout_setup_required":
        setup_followup = _setup_followup(version.method.current_version, version)
    is_eur = (
        profile.currency == "EUR" if profile is not None
        else payout.payout_currency == "EUR"
    )
    return {
        "present": profile is not None,
        "is_eur": is_eur,
        "is_dzd": bool(profile) and not is_eur,
        "currency": profile.currency if profile else payout.payout_currency,
        "ccp_masked": f"•••• {profile.ccp_last_four}" if profile and not is_eur else "—",
        "rip_masked": f"•••• {profile.rip_last_four}" if profile and not is_eur else "—",
        # There is no last-four for the two-digit CCP key: showing any part of
        # it is showing the key. It is masked whole and only ever revealed.
        "key_masked": "••" if profile and not is_eur else "—",
        "iban_masked": (
            f"•••• {profile.iban_last_four}" if is_eur else "—"
        ),
        "bank_country": profile.bank_country if is_eur else "",
        "bank_country_name": FLAGS.get(profile.bank_country, (profile.bank_country,))[0] if is_eur else "",
        "bank_name_masked": "Hidden until shown" if is_eur else "—",
        "profile_reference": str(profile.public_reference) if profile else "",
        "submitted_at": profile.submitted_at if profile else None,
        "version_sequence": version.sequence if version else None,
        "version_reference": str(version.public_reference) if version else "",
        "locked_at": payout.snapshot_at,
        "review": {
            "label": review_label,
            "tone": review_tone,
            "reason": _humanize(getattr(review, "reason_code", "")),
            "reason_code": getattr(review, "reason_code", ""),
            "reviewer": _person(getattr(review, "reviewer", None)),
            "decided_at": getattr(review, "created_at", None),
            "approved": approved_profile(profile, funded_payout=payout),
        },
        "newer_version": newer,
        "setup_followup": setup_followup,
        "replaced": replaced,
        "corrected_after_return": any(
            row.reason_code == CORRECTED_REASON
            for row in getattr(
                payout,
                "_view_amendments",
                payout.instruction_amendments.all(),
            )
        ),
        "initial_setup_reconciled": any(
            row.reason_code == INITIAL_SETUP_REASON
            for row in getattr(
                payout,
                "_view_amendments",
                payout.instruction_amendments.all(),
            )
        ),
        "unapproved_profile_replaced": any(
            row.reason_code == UNAPPROVED_CORRECTION_REASON
            for row in getattr(
                payout,
                "_view_amendments",
                payout.instruction_amendments.all(),
            )
        ),
    }


def proof_of(profile, payout=None) -> dict:
    """The Traveler's crossed cheque or bank document: proof of their account.

    Not the transfer receipt, and never presented as one — the two are
    different documents from different people proving different things, and the
    approved trilingual label is carried verbatim.
    """

    evidence = getattr(profile, "evidence", None) if profile else None
    is_eur = (
        profile.currency == "EUR" if profile is not None
        else bool(payout and payout.payout_currency == "EUR")
    )
    return {
        "present": bool(evidence and evidence.upload_state == "complete"),
        "reference": str(evidence.public_reference) if evidence else "",
        "mime": getattr(evidence, "mime_type", ""),
        "uploaded_at": getattr(evidence, "created_at", None),
        "is_eur": is_eur,
        "labels": BANK_DOCUMENT_LABELS if is_eur else CHEQUE_LABELS,
    }


def receipts_of(payout) -> list[dict]:
    """Every transfer receipt ever attached, newest first.

    Revisions append. A correction adds a document; it never replaces the one
    an operator already attested to, which is why this is a list and not a
    field.
    """

    from apps.finance.models import ManualPayoutReceipt

    rows = (
        ManualPayoutReceipt.objects.filter(attempt__payout=payout)
        .select_related("evidence", "operator", "attempt")
        .order_by("-attempt__sequence", "-revision")
    )
    return [
        {
            "revision": row.revision,
            "instruction": row.attempt.sequence,
            "reference": str(row.evidence.public_reference),
            "operator": _person(row.operator),
            "recorded_at": row.recorded_at,
            "completed_attested": row.completed_attested,
            "mime": row.evidence.mime_type,
        }
        for row in rows
    ]


def returns_of(payout) -> list[dict]:
    """Every bank-return document attached to this payout, newest first."""

    rows = getattr(
        payout,
        "_view_events",
        payout.events.select_related("actor", "evidence").order_by("-sequence"),
    )
    return [
        {
            "sequence": event.sequence,
            "reference": str(event.evidence.public_reference),
            "operator": _person(event.actor),
            "recorded_at": event.occurred_at or event.recorded_at,
            "mime": event.evidence.mime_type,
        }
        for event in rows
        if event.reason_code == "manual_transfer_returned" and event.evidence_id
    ]


def blockers_of(payout, destination, *, holds) -> list[dict]:
    """Everything that would refuse a transfer, named before it is clicked.

    Order is the order an operator can act on them: what they can fix, then
    what they must wait for, then what belongs to someone else.
    """

    found: list[dict] = []
    if payout.block_reason:
        title, detail = BLOCK_REASONS.get(
            payout.block_reason,
            (_humanize(payout.block_reason), "The backend recorded this block."),
        )
        if payout.block_reason == "payout_setup_required" and payout.payout_currency == "EUR":
            detail = (
                "The frozen destination has no approved bank-document review, so "
                "no transfer may be prepared."
            )
        found.append({"title": title, "detail": detail, "code": payout.block_reason})
    if (
        destination["present"]
        and not destination["review"]["approved"]
        # `payout_setup_required` is the backend's name for exactly this, and it
        # is already in the list above. Saying it twice reads as two problems.
        and payout.block_reason != "payout_setup_required"
    ):
        found.append(
            {
                "title": "Traveler payout profile needs review",
                "detail": "The frozen crossed cheque has no current approval, so "
                "the destination is not usable.",
                "code": "profile_review_required",
            }
        )
    for hold in holds:
        found.append(
            {
                "title": "Finance hold",
                "detail": HOLD_REASONS.get(
                    hold.reason_code, _humanize(hold.reason_code)
                ),
                "code": hold.reason_code,
            }
        )
    deal = payout.deal
    settlement_award = payout.eligibility_basis in SETTLEMENT_BASES
    if not settlement_award and not deal.delivery_confirmed_at:
        found.append(
            {
                "title": "Delivery is not confirmed",
                "detail": "No verified delivery code has closed this Deal.",
                "code": "delivery_unconfirmed",
            }
        )
    elif deal.protection_ends_at and deal.protection_ends_at > timezone.now():
        found.append(
            {
                "title": "Protection period still active",
                "detail": f"Ends {when(deal.protection_ends_at)}.",
                "code": "protection_open",
            }
        )
    active_disputes = getattr(deal, "_active_disputes", None)
    if (
        bool(active_disputes)
        if active_disputes is not None
        else deal.disputes.filter(status__in=Dispute.ACTIVE_STATUSES).exists()
    ):
        found.append(
            {
                "title": "Active dispute",
                "detail": "A dispute freezes this payout until it is resolved.",
                "code": "dispute_active",
            }
        )
    if has_unresolved_reversal_event(payout):
        found.append(
            {
                "title": "Provider dispute or refund still being checked",
                "detail": "A card dispute or refund notice from Stripe for this "
                "payment has not finished processing yet.",
                "code": "provider_reversal_unresolved",
            }
        )
    balance = None
    if not settlement_award:
        balance_rows = getattr(deal, "_balance_orders", None)
        balance = (
            balance_rows[0]
            if balance_rows is not None and balance_rows
            else None
            if balance_rows is not None
            else PaymentOrder.objects.filter(
                deal_id=payout.deal_id, purpose="deal_balance"
            )
            .exclude(status="cancelled")
            .order_by("-pk")
            .first()
        )
    if not settlement_award and balance is None:
        found.append(
            {
                "title": "No live balance obligation",
                "detail": "This Deal has no payment order to draw the payout from.",
                "code": "balance_order_missing",
            }
        )
    elif balance and (balance.outstanding_eur_cents or balance.refunded_eur_cents):
        found.append(
            {
                "title": "Funding is not settled",
                "detail": "The Sender's payment is not fully captured, or part of "
                "it is being refunded.",
                "code": "funding_unsettled",
            }
        )
    if payout.payout_currency == "DZD" and not settings.PAYOUT_DZD_EXECUTION_ENABLED:
        found.append(
            {
                "title": "DZD execution is switched off",
                "detail": "Manual DZD execution is globally disabled in this "
                "environment. Nothing on this page can move money.",
                "code": "dzd_execution_disabled",
            }
        )
    return found


def timeline_of(payout, profile=None) -> list[dict]:
    """The audit trail, read as an operational history rather than a log.

    Payout events alone start the story too late. What an operator wants to know
    about a destination — when the Traveler submitted it, who reviewed it and on
    what grounds — lives on the profile and its reviews, not on the payout, so
    those rows are merged in and the whole thing is ordered by when it happened.
    Nothing sensitive is carried: a review contributes its verdict, its reason
    code and its reviewer, never any account value.
    """

    entries = []
    if profile is not None:
        entries.append(
            {
                "sequence": 0,
                "title": "Traveler submitted payout details",
                "detail": (
                    "The bank account details and bank document were stored "
                    "encrypted as an immutable profile revision."
                    if profile.currency == "EUR"
                    else "The CCP account and the crossed cheque were stored "
                    "encrypted as an immutable profile revision."
                ),
                "previous_state": "",
                "new_state": "",
                "actor": _person(profile.method.traveler),
                "at": profile.submitted_at,
                "age": age_label(profile.submitted_at),
                "evidence_reference": "",
                "settled": False,
            }
        )
        for review in sorted(profile.reviews.all(), key=lambda row: row.pk):
            label, _tone = REVIEW_STATES.get(review.status, ("Reviewed", "mute"))
            entries.append(
                {
                    "sequence": 0,
                    "title": f"Payout profile {label.lower()}",
                    "detail": f"Name check: {_humanize(review.reason_code)}.",
                    "previous_state": "",
                    "new_state": "",
                    "actor": _person(review.reviewer),
                    "at": review.created_at,
                    "age": age_label(review.created_at),
                    "evidence_reference": "",
                    "settled": False,
                }
            )

    rows = getattr(
        payout,
        "_view_events",
        payout.events.select_related("actor", "evidence").order_by("-sequence"),
    )
    for event in rows:
        title, detail = EVENT_LABELS.get(
            event.reason_code, (_humanize(event.reason_code), "")
        )
        if event.reason_code == "funding_snapshot" and payout.payout_currency == "EUR":
            detail = (
                "Currency, payout method version and destination were snapshotted "
                "at funding and cannot change for this payout."
            )
        entries.append(
            {
                "sequence": event.sequence,
                "title": title,
                "detail": detail,
                "previous_state": event.previous_state,
                "new_state": event.new_state,
                "actor": _person(event.actor) or "Wassla",
                "at": event.occurred_at or event.recorded_at,
                "age": age_label(event.occurred_at or event.recorded_at),
                "evidence_reference": (
                    str(event.evidence.public_reference) if event.evidence_id else ""
                ),
                "settled": event.reason_code == "manual_transfer_settled",
            }
        )
    # Newest first. Two rows written in the same second keep the payout event
    # above the profile row, which is the order they are read in.
    entries.sort(key=lambda entry: (entry["at"], entry["sequence"]), reverse=True)
    return entries


def releasable_hold_ids(user, payout) -> set[int]:
    """The holds a payout page offers to release, mirroring `clear_hold`.

    On a case that is not the staff member's own: a hold they opened, a hold
    of the traveler's ban, or a closed provider dispute's hold. `clear_hold`
    re-checks every one.
    """

    if not has_admin_permission(user, "manage_payout_holds") or user.pk in (
        payout.traveler_id,
        payout.deal.sender_id,
    ):
        return set()
    releasable = (
        (Q(opened_by=user) & ~Q(kind="provider_dispute"))
        | Q(kind="fraud", reason_code=BAN_HOLD)
        | closed_dispute_hold()
    )
    return set(active_holds(payout).filter(releasable).values_list("pk", flat=True))


def _has_manual_recovery_caps(user) -> bool:
    return all(
        has_admin_permission(user, code)
        for code in (
            "view_payouts",
            "retry_payouts",
            "view_payout_sensitive",
            "view_payout_evidence",
            "cancel_manual_payouts",
        )
    )


def _manual_mode_ready(payout, user) -> bool:
    from config.settings.payments import payment_mode

    return bool(
        _has_manual_recovery_caps(user)
        and user.pk not in (payout.traveler_id, payout.deal.sender_id)
        and payout.method == "manual"
        and payout.snapshot_version
        and payout.active_instruction_version_id
        and payout.payout_currency in ("DZD", "EUR")
        and payout.provider_mode == payment_mode(settings)
    )


def _cancel_eligible(payout, attempt, *, user, holds, blockers) -> bool:
    """Mirror `payout_manual.cancel_unsent` for the Cancel unsent payout form.

    Presentation only: the service re-checks every condition under row locks.
    """

    from apps.finance import payout_manual

    return bool(
        _manual_mode_ready(payout, user)
        and not holds
        and not any(blocker["code"] == "dispute_active" for blocker in blockers)
        and payout_manual.cancel_attempt_matches(payout, attempt)
    )


def _return_eligible(payout, attempt, *, user, holds, blockers) -> bool:
    """Mirror `payout_manual.record_returned` for the bank-return form."""

    from apps.finance import payout_manual

    return bool(
        _manual_mode_ready(payout, user)
        and not holds
        and not any(blocker["code"] == "dispute_active" for blocker in blockers)
        and payout_manual.return_attempt_matches(payout, attempt)
    )


def _handover_eligible(payout, attempt, *, user) -> bool:
    """Mirror `payout_manual.take_over`. Holds and disputes never stop handover."""

    from apps.finance import payout_manual

    return bool(
        _manual_mode_ready(payout, user)
        and attempt is not None
        and attempt.operator_id != user.pk
        and payout_manual.handover_attempt_matches(payout, attempt)
    )


#: The tag beside the title: the colour and the drawing of each state. Terracotta:
#: this member of staff must act; blue: the system or somebody else moves next.
TAG_LOOKS: dict[str, tuple[str, str]] = {
    "not_eligible": ("on", "clock"),
    "blocked": ("needs", "alert"),
    "frozen": ("bad", "lock"),
    "eligible": ("needs", "alert"),
    "scheduled": ("on", "clock"),
    "processing": ("on", "clock"),
    "sent": ("on", "clock"),
    "paid": ("ok", "done"),
    "failed": ("bad", "failed"),
    "cancelled": ("bad", "failed"),
}


def tag_of(state: dict, claim: dict) -> dict:
    label, code = state["label"], state["code"]
    tone, icon = TAG_LOOKS.get(code, ("", "clock"))
    if label == "On hold":
        tone, icon = "needs", "pause"
    elif label == "Blocked":
        tone, icon = "needs", "alert"
    elif claim["mine"] and code in ("scheduled", "processing"):
        tone, icon = "needs", "alert"
        if code == "processing":
            label = "Waiting for your receipt"
    return {"label": label, "tone": tone, "icon": icon}


def progress_of(view: dict) -> list[dict]:
    """The payout's five moments, and whose turn it is on the current one."""

    payout, claim, may = view["payout"], view["claim"], view["may"]
    status = payout.status
    reached = {"eligible": 1, "scheduled": 2, "processing": 3, "sent": 4, "paid": 5}.get(status)
    if reached is None:
        reached = 1 if payout.eligible_at else 0
    who = "you" if claim["mine"] else claim["operator"]
    ends = payout.deal.protection_ends_at
    done = [
        when(payout.eligible_at),
        f"By {who}, {when(claim['claimed_at'])}" if claim["claimed"] else when(claim["claimed_at"]),
        when(claim["committed_at"]),
        when(payout.sent_at),
        when(payout.paid_at),
    ]
    holder = f"Waiting for {claim['operator']}" if claim["operator"] else "Waiting"
    waiting = [
        f"Protection ends {when(ends)}" if status == "not_eligible" and ends else "",
        "Waiting",
        holder,
        holder,
        "Not confirmed by the bank yet",
    ]
    mine = [False, may["prepare"], may["begin"], may["receipt"], may["settle"]]
    steps = []
    for index, name in enumerate(("Due", "Claim", "Transfer", "Receipt", "Paid")):
        step = {"name": name, "state": "", "line": "", "mine": False}
        if index < reached:
            step.update(state="done", line=done[index])
        elif index == reached and status != "cancelled":
            step.update(state="now", line=waiting[index], mine=mine[index])
            if mine[index]:
                step["line"] = "Waiting for you"
            if status in ("frozen", "blocked", "failed") or view["state"]["label"] == "Blocked":
                step.update(state="stuck", line=view["state"]["label"])
            elif view["holds"] and status != "not_eligible":
                yours = any(hold["releasable"] for hold in view["holds"])
                step.update(line="On hold, yours to release" if yours else "On hold", mine=yours)
        steps.append(step)
    return steps


def checks_of(view: dict) -> list[dict]:
    """What "may it be paid?" rests on, each a fact the backend's gate also reads."""

    from .console_payout_reviews import name_comparison_label

    payout, destination = view["payout"], view["destination"]
    deal = payout.deal
    codes = {blocker["code"] for blocker in view["blockers"]}
    rows = []

    def row(ok, title, detail="", icon=""):
        rows.append({"ok": ok, "title": title, "detail": detail, "icon": icon or ("check" if ok else "alert")})

    for hold in view["holds"]:
        row(False, "On hold", f"By {hold['opened_by'] or 'Wassla'}, {when(hold['opened_at'])}", "pause")
    # The traveler's ID is checked inside this approval, as `approved_profile` does.
    review = destination["review"]
    detail = f"Version {destination['version_sequence']}" if destination["present"] else "No account"
    detail += f". {name_comparison_label(review['reason_code']) or review['label']}"
    row(review["approved"], "Payout method approved" if review["approved"] else "Payout method not approved",
        detail)
    settlement = payout.eligibility_basis in SETTLEMENT_BASES
    if settlement:
        row(True, "Owed by a decision", "No delivery code is needed")
    else:
        row(bool(deal.delivery_confirmed_at),
            "Delivery confirmed" if deal.delivery_confirmed_at else "Delivery not confirmed",
            when(deal.delivery_confirmed_at) if deal.delivery_confirmed_at else "")
    if deal.protection_ends_at:
        over = "protection_open" not in codes
        row(over, "Protection period over" if over else "Protection period still running",
            when(deal.protection_ends_at))
    disputed = "dispute_active" in codes
    row(not disputed, "An active dispute" if disputed else
        ("No dispute" if view["holds"] else "No dispute, no hold"))
    if view["amounts"]["is_dzd"]:
        on = "dzd_execution_disabled" not in codes
        row(on, "Dinar transfers are on" if on else "Dinar transfers are off", "Set by the technical team")
    shown = {"protection_open", "delivery_unconfirmed", "dispute_active", "dzd_execution_disabled",
             "payout_setup_required", "profile_review_required"}
    holds = {hold["reason_code"] for hold in view["holds"]}
    for blocker in view["blockers"]:
        if blocker["code"] not in shown | holds:
            row(False, blocker["title"], blocker["detail"])
    return rows


def log_of(timeline: list[dict]) -> list[dict]:
    """The history for `_log.html`: what happened, who did it."""

    return [
        {
            "at": entry["at"],
            "title": entry["title"],
            "text": ". ".join(part for part in (entry["actor"], entry["detail"]) if part),
        }
        for entry in timeline
    ]


def manual_view(payout, *, user, revealed=None) -> dict:
    """Everything the manual DZD payout screen renders, and nothing else."""

    version = (
        payout.active_instruction_version
        if payout.active_instruction_version_id
        else None
    )
    profile = version.dzd_profile_revision if version else None
    attempts = getattr(payout, "_view_attempts", None)
    attempt = (
        attempts[0]
        if attempts is not None and attempts
        else None
        if attempts is not None
        else payout.attempts.select_related("operator").order_by("-sequence").first()
    )
    holds = list(active_holds(payout).select_related("opened_by").order_by("pk"))
    disputes_by_ref = hold_disputes_by_ref(holds)
    releasable = releasable_hold_ids(user, payout)
    destination = destination_of(payout, profile, version)
    receipts = receipts_of(payout)
    blockers = blockers_of(payout, destination, holds=holds)
    claimed_by_me = bool(attempt and attempt.operator_id == user.pk)
    live_claim = bool(
        attempt and attempt.status in ("prepared", "dispatch_committed", "sent")
    )

    def may(*codes: str) -> bool:
        return all(has_admin_permission(user, code) for code in codes)

    may_execute = may(
        "view_payouts", "retry_payouts", "view_payout_sensitive", "view_payout_evidence"
    )
    unblocked = not blockers
    own_case = user.pk in (payout.traveler_id, payout.deal.sender_id)
    cancel_unsent = _cancel_eligible(
        payout, attempt, user=user, holds=holds, blockers=blockers
    )
    can_return = _return_eligible(
        payout, attempt, user=user, holds=holds, blockers=blockers
    )
    can_handover = _handover_eligible(payout, attempt, user=user)
    corrected = details_after_return(payout)

    view = {
        "payout": payout,
        "reference": str(payout.public_reference),
        "deal_id": payout.deal_id,
        "sent_back": sent_back(payout),
        "corrected_sequence": corrected.sequence if corrected else None,
        "tracking_number": tracking.for_deal(payout.deal),
        "traveler": {
            "name": _person(payout.traveler),
            "email": payout.traveler.email,
            "id": payout.traveler_id,
        },
        "state": state_of(payout, holds=holds, blockers=blockers),
        "amounts": amounts_of(payout),
        "destination": destination,
        "proof": proof_of(profile, payout),
        "receipt_labels": RECEIPT_LABELS,
        "receipts": receipts,
        "returns": returns_of(payout),
        "blockers": blockers,
        "holds": [
            {
                "id": hold.pk,
                "kind": hold.kind,
                "reason_code": hold.reason_code,
                "reason": HOLD_REASONS.get(
                    hold.reason_code, _humanize(hold.reason_code)
                ),
                "amount": hold_amount_text(hold, disputes_by_ref=disputes_by_ref),
                "generation": hold.generation,
                "opened_at": hold.opened_at,
                "opened_by": _person(hold.opened_by),
                "releasable": hold.pk in releasable,
            }
            for hold in holds
        ],
        "claim": {
            "claimed": live_claim,
            "mine": live_claim and claimed_by_me,
            "operator": _person(getattr(attempt, "operator", None))
            if live_claim
            else "",
            "instruction": attempt.sequence if attempt else None,
            "claimed_at": attempt.created_at if attempt else None,
            "committed_at": attempt.committed_at if attempt else None,
            "attempt_state": attempt.status if attempt else "",
        },
        "timeline": timeline_of(payout, profile),
        "milestones": {
            "eligible_at": payout.eligible_at,
            "scheduled_for": payout.scheduled_for,
            "committed_at": attempt.committed_at if attempt else None,
            "sent_at": payout.sent_at,
            "paid_at": payout.paid_at,
        },
        "execution_enabled": (
            payout.payout_currency == "EUR"
            or settings.PAYOUT_DZD_EXECUTION_ENABLED
        ),
        "state_version": payout.state_version,
        "revealed": revealed,
        "cancel": {
            "may": cancel_unsent,
            "sequence": attempt.sequence if cancel_unsent else None,
        },
        "returned": {
            "may": can_return,
            "sequence": attempt.sequence if can_return else None,
        },
        "handover": {
            "may": can_handover,
            "sequence": attempt.sequence if can_handover else None,
            "requires_check": bool(
                can_handover and attempt.status in ("dispatch_committed", "sent")
            ),
        },
        # Each control is offered only where the backend would accept it. The
        # server re-checks every one of these; this only keeps the operator from
        # discovering a refusal by clicking.
        "may": {
            "reveal": may("view_payout_sensitive", "view_payouts")
            and destination["present"],
            "evidence": may("view_payout_sensitive", "view_payout_evidence"),
            "review": may(
                "review_payout_profiles",
                "view_payout_sensitive",
                "view_payout_evidence",
            )
            and destination["present"]
            and not destination["review"]["approved"]
            and not destination["replaced"]
            and not own_case,
            "prepare": may_execute
            and not own_case
            and unblocked
            and payout.status == "eligible"
            and not live_claim
            and not corrected,
            "use_new_details": may_execute
            and may("review_payout_profiles")
            and not own_case
            and bool(corrected),
            "begin": may_execute
            and not own_case
            and unblocked
            and payout.status == "scheduled"
            and claimed_by_me,
            "release": may_execute
            and payout.status == "scheduled"
            and claimed_by_me
            and not (attempt and attempt.committed_at),
            "receipt": may_execute
            and not own_case
            and unblocked
            and payout.status in ("processing", "sent")
            and claimed_by_me,
            "settle": may_execute
            and not own_case
            and unblocked
            and payout.status in ("processing", "sent")
            and claimed_by_me,
            "hold": may("manage_payout_holds"),
        },
    }
    held = {hold["reason"] for hold in view["holds"]}
    # What stops it besides a Finance hold, which has its own panel.
    view["stops"] = [b for b in view["blockers"] if not (b["title"] == "Finance hold" and b["detail"] in held)]
    view["tag"] = tag_of(view["state"], view["claim"])
    view["log"] = log_of(view["timeline"])
    return view
