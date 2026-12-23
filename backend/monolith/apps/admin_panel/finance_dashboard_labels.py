"""Operator wording for the H5 Finance vocabulary.

Every key here names something the H5 backend already returns. Nothing in this
module computes, converts or combines money: it maps an enum the database
stores to the words a Finance operator reads, and says what each state means
in one sentence. When H5 adds a state this file has no wording for, the
presenter falls back to the raw key with its underscores removed, so an unknown
state stays visible rather than being silently dropped.
"""

from __future__ import annotations

MODES = {
    "test": "TEST",
    "live": "LIVE",
    "legacy_unknown": "Unknown, old records",
}

MODE_HELP = {
    "test": "Provider sandbox money. Nothing counted here is real cash.",
    "live": "Real money.",
    "legacy_unknown": (
        "Historical rows whose provider environment was never recorded. They "
        "are reported on their own and are never counted as TEST or LIVE."
    ),
}

PERIODS = (
    ("today", "Today"),
    ("7d", "7 days"),
    ("30d", "30 days"),
    ("custom", "Choose dates"),
)

PROVIDERS = {"stripe": "Stripe", "chargily": "Chargily"}


def provider_word(code, *, in_sentence=False) -> str:
    """A payment provider by name; the provider of local tests in words."""

    if code == "mock":
        return "the test provider" if in_sentence else "Test provider"
    return PROVIDERS.get(code) or humanise(code)


#: The ways of paying a traveler, in the words of the payout register.
RAILS = {
    "stripe_eur": "Euro, by Stripe",
    "manual_dzd": "Dinar, by hand",
    "manual_eur": "Euro, by hand",
    "legacy_unclassified": "Not classified",
}

RAIL_HELP = {
    "stripe_eur": (
        "Wassla moves euros to the Traveler's connected account, and then the "
        "bank pays them out. Those are two different steps."
    ),
    "manual_dzd": (
        "A person at Wassla sends Algerian dinars by hand, against a "
        "settlement amount frozen when the instruction was created."
    ),
    "manual_eur": (
        "A person at Wassla sends euros by international bank transfer from "
        "the platform account, with Wassla paying the sending fee (SHA)."
    ),
    "legacy_unclassified": (
        "Awards created before the rail was stored as a frozen method and "
        "currency. They belong to neither rail and are shown here so they are "
        "not quietly missing from both."
    ),
}

HELD_CHOICES = (
    ("", "Any"),
    ("true", "Held or disputed"),
    ("false", "Not held and not disputed"),
    ("disputed", "Disputed only"),
)

FUNDING_MIX = {
    "stripe": "Stripe",
    "chargily": "Chargily",
    "mixed": "Stripe and Chargily",
    "unclassified": "Not known",
}

#: Exclusive Traveler-liability buckets, ordered the way an obligation normally
#: travels rather than in the backend's precedence order.
LIABILITY_ORDER = (
    "pre_delivery",
    "protection",
    "awaiting_release",
    "scheduled",
    "eligible",
    "processing",
    "sent",
    "held",
    "disputed",
    "blocked",
    "inconsistent",
)

LIABILITY_LABELS = {
    "pre_delivery": "Funded, not yet delivered",
    "protection": "In the protection period",
    "awaiting_release": "Awaiting a release decision",
    "scheduled": "Scheduled for payout",
    "eligible": "Ready for payout",
    "processing": "Being sent or already committed",
    "sent": "Marked sent",
    "held": "On hold",
    "disputed": "Disputed",
    "blocked": "Blocked",
    "inconsistent": "Inconsistent, needs review",
}

LIABILITY_HELP = {
    "pre_delivery": "The sender has paid. Delivery is not confirmed yet.",
    "protection": "Delivered. The time to open a dispute is still running.",
    "awaiting_release": (
        "Money is owed and nothing has released it yet. Time passing alone does "
        "not release it."
    ),
    "scheduled": "Released and waiting in line to be sent.",
    "eligible": "Released, nothing blocks it, waiting to be sent.",
    "processing": (
        "A transfer was asked for, or the money is already at the payment "
        "provider."
    ),
    "sent": "Recorded as sent.",
    "held": "A Finance hold stops this payout.",
    "disputed": "A dispute in Wassla or at the payment provider freezes this payout.",
    "blocked": "Blocked or failed for a real reason.",
    "inconsistent": (
        "The amount owed and the payout’s state disagree. A fault in the books, "
        "not a task."
    ),
}

#: Operational rail stages, ordered along each rail's real lifecycle.
STRIPE_STAGE_ORDER = (
    "pre_delivery",
    "protection",
    "awaiting_release",
    "scheduled",
    "eligible",
    "transfer_committed_or_unknown",
    "connected_funds",
    "connected_balance_pending",
    "bank_processing",
    "bank_in_transit",
    "settled",
    "failed_or_returned",
    "blocked_or_failed",
    "held",
    "disputed",
    "sent",
    "processing",
    "inconsistent",
)

MANUAL_STAGE_ORDER = (
    "pre_delivery",
    "protection",
    "awaiting_release",
    "scheduled",
    "waiting_for_finance",
    "claimed",
    "transfer_processing",
    "transfer_sent",
    "settled",
    "blocked_or_failed",
    "failed_or_returned",
    "held",
    "disputed",
    "eligible",
    "processing",
    "inconsistent",
)

STAGE_LABELS = {
    "settled": "Paid",
    "failed_or_returned": "Bank payout failed or returned",
    "blocked_or_failed": "Blocked or failed",
    # The bucket fallback and the rail stage are different facts and must not
    # share a label: one is a stored block reason, the other a blocked or
    # failed payout record. Two identical options in the stage filter would be
    # unusable with a screen reader and ambiguous with one.
    "blocked": "Blocked by a stored reason",
    "transfer_sent": "Transfer sent",
    "transfer_processing": "Being sent",
    "claimed": "Claimed by Finance",
    "waiting_for_finance": "Waiting for Finance",
    "bank_in_transit": "Bank payout in transit",
    "bank_processing": "Bank payout processing",
    "connected_balance_pending": "Connected balance not yet available",
    "connected_funds": "Money at the connected account",
    "transfer_committed_or_unknown": "Transfer committed, outcome unconfirmed",
    **{key: label for key, label in LIABILITY_LABELS.items() if key != "blocked"},
}

STAGE_HELP = {
    "settled": (
        "Money has reached the Traveler. This is a current-state count, not the "
        "period's paid flow."
    ),
    "failed_or_returned": (
        "The bank refused or returned the payout. The Traveler is still owed."
    ),
    "transfer_sent": "A person recorded the dinar transfer as sent.",
    "transfer_processing": "A person is sending the dinar transfer now.",
    "claimed": "A Finance operator has taken this instruction.",
    "waiting_for_finance": "Released, and no operator has picked it up yet.",
    "bank_in_transit": "The bank holds the money and is moving it.",
    "bank_processing": "The bank payout exists and has not started moving.",
    "connected_balance_pending": (
        "The transfer landed, and the connected balance is not yet available to "
        "pay out."
    ),
    "connected_funds": (
        "Wassla's euros are at the Traveler's connected account. The Traveler "
        "has not been paid."
    ),
    "transfer_committed_or_unknown": (
        "An instruction was accepted, or its outcome is unknown. Nothing new "
        "will be sent for it."
    ),
    **LIABILITY_HELP,
}

#: `integrity.comparisons`.
COMPARISON_LABELS = {
    "traveler_state_to_ledger": "Unpaid payouts, one by one",
    "traveler_dashboard_to_ledger": "Owed to travelers, in total",
    "applied_funding": "Paid by senders",
    "finalized_refunds": "Returned to senders",
    "paid_settlements": "Paid to travelers",
    "platform_recognition_partition": "Wassla’s fee",
}

COMPARISON_HELP = {
    "traveler_state_to_ledger": (
        "Each payout against its own delivery, so two opposite gaps cannot hide each other"
    ),
    "traveler_dashboard_to_ledger": "Also finds money in the ledger that no payout claims",
    "applied_funding": "Payments used for an order against the money that came in",
    "finalized_refunds": "Finished refunds against the refunds in the ledger",
    "paid_settlements": "Payouts marked paid against the debts that were cleared",
    "platform_recognition_partition": "Earned and not yet earned, against the whole fee account",
}

WARNING_LABELS = {
    "legacy_refund_ledger_mode_attributed_from_agreeing_refund_and_capture": (
        "Some old ledger lines had no TEST or LIVE mark. They are counted here "
        "because their refund and their payment agree on it."
    ),
    "failed_refund_entitlement_requires_review": (
        "Some refunds failed. A person has to decide whether the sender is still "
        "owed that money."
    ),
    "provider_dispute_canonical_amount_incomplete": (
        "At least one dispute at a payment provider has no stored euro amount, "
        "so the disputes total is incomplete."
    ),
    "unclassified_funding_provenance": (
        "For at least one payout it is not known whether the money came through "
        "Stripe or Chargily."
    ),
    "legacy_mode_not_test_or_live": (
        "These are old records with no TEST or LIVE mark. They are reported on "
        "their own."
    ),
}

#: What the server says about the books check in its own terms, each in plain
#: words. The server's sentences stay on the page too, under "How this page is made".
PLAIN = {
    "No physical provider cash or available-to-spend assertion.": (
        "It cannot say how much money Stripe or Chargily really hold for Wassla, "
        "or how much of it can be spent."
    ),
    "Recognition is a read-only H0 earning-evidence projection; no new earned-revenue accounts or statutory/tax ledger.": (
        "Earned and not yet earned are worked out from the records when the page "
        "is opened. There is no separate book of earnings, and these are not tax "
        "or legal accounts."
    ),
    "Failed refund executions are separate; current reservation semantics do not establish remaining entitlement.": (
        "Failed refunds are counted apart. The records do not say whether the "
        "sender is still owed that money."
    ),
    "Legacy/unknown mode requires its own explicit query; no name-based QA exclusions.": (
        "Old records with no TEST or LIVE mark are shown only when you choose "
        "them. No record is left out because its name looks like a test."
    ),
    "Exact source for cash/refunds/reservations; any-source Deal cohort for revenue/liability. Mixed cohorts overlap and are not additive.": (
        "Money in, refunds and money set aside are counted under the provider they "
        "came through. Earned and owed figures filtered to one provider count every "
        "delivery that used it at all, so a delivery paid through both counts under "
        "each and the two must not be added."
    ),
    "Existing ledger does not preserve category attribution of final settlement corrections.": (
        "The ledger does not keep which of the two a final settlement correction "
        "belongs to."
    ),
    "read_only_evidence_projection_of_existing_platform_share_ledger": (
        "Worked out from Wassla’s share in the ledger when the page is opened"
    ),
    "unavailable_no_provider_balance_observation": (
        "Not known: Wassla asks no provider for its balance"
    ),
    "derived_from_authoritative_payment_attempt": (
        "Old lines that took TEST or LIVE from their payment"
    ),
}

#: Why a payout needs somebody (`payout_attention`), and who.
ATTENTION_REASONS = {
    "payout_failed": "The payout failed",
    "payout_returned": "The bank sent it back",
    "dispute_active": "In a dispute",
    "payout_on_hold": "Held back",
    "payout_profile_under_review": "Payout method under review",
    "payout_setup_required": "No payout method set up",
    "payout_profile_needs_attention": "Payout method needs a fix",
    "connected_balance_pending": "Stripe balance not yet available",
}

ATTENTION_OWNERS = {
    "finance": "Finance to act",
    "provider": "Stripe to act",
    "traveler": "Traveler to act",
}

DATA_ISSUE_LABELS = {
    "successful_capture_missing_timestamp": "Payments that succeeded with no date",
    "successful_refund_missing_timestamp": "Finished refunds with no date",
    "discharge_without_payout_evidence": (
        "Debts cleared with no proof of payment on the payout"
    ),
}

INTEGRITY_STATES = {
    "ok": (
        "Yes, the books agree",
        "ok",
        "All six checks match to the cent, and every transaction in the ledger balances.",
    ),
    "warning": (
        "Yes, with limits stated below",
        "wait",
        "The totals match. Some limits, listed below, apply to how they were "
        "worked out.",
    ),
    "mismatch": (
        "No, the books do not agree",
        "bad",
        "A check or a record disagrees. Look at it before anyone sends money again.",
    ),
}

#: Metric key → the noun its `count` counts. H5 is explicit that ledger-entry,
#: payout and refund counts are not interchangeable, so no bare number is ever
#: printed next to an amount.
COUNT_NOUNS = {
    "gross_funded": ("funding entry", "funding entries"),
    "deposits_collected": ("posting payment entry", "posting payment entries"),
    "deposits_credited": ("credit entry", "credit entries"),
    "deposits_held": ("posting payment entry", "posting payment entries"),
    "deposits_refunded": ("refund", "refunds"),
    "recognized_revenue": ("ledger entry", "ledger entries"),
    "pending_earnings": ("ledger entry", "ledger entries"),
    "traveler_outstanding": ("payout", "payouts"),
    "payouts_settled": ("discharge entry", "discharge entries"),
    "payout_returns": ("return entry", "return entries"),
    "connected_funds": ("ledger entry", "ledger entries"),
    "bank_in_transit": ("ledger entry", "ledger entries"),
    "externally_committed": ("payout", "payouts"),
    "source_reserved": ("reservation", "reservations"),
    "provider_disputes": ("dispute", "disputes"),
    "refunds_requested": ("refund", "refunds"),
    "refunds_processing": ("refund", "refunds"),
    "refunds_outstanding": ("refund", "refunds"),
    "refunds_failed": ("refund", "refunds"),
    "refunds_finalized": ("refund", "refunds"),
    "refunds_applied": ("refund", "refunds"),
    "user_disputed_payouts": ("payout", "payouts"),
    "held_payouts": ("payout", "payouts"),
    "provider_disputed_payouts": ("payout", "payouts"),
    "payout_operations": ("payout", "payouts"),
}

#: Column wording for the drilldown tables, keyed by the field name H5 emits.
FIELD_LABELS = {
    "amount_eur_cents": "Amount",
    "tracking_number": "Tracking number",
    "traveler_reference": "Traveler",
    "payout_reference": "Payout",
    "order_reference": "Order",
    "payout_reference_link": "Payout",
    "source_attempt_order_reference": "Source order",
    "row_reference": "Row",
    "status": "State",
    "bucket": "Liability bucket",
    "rail": "How it is paid",
    "operation_stage": "Stage",
    "funding_mix": "Funding source",
    "payout_amount_minor": "Frozen settlement",
    "payout_currency": "Settlement currency",
    "payout_amount_exponent": "Settlement exponent",
    "fx_rate_micros": "Frozen rate",
    "fx_snapshot_at": "Rate frozen at",
    "provider": "Provider",
    "purpose": "Purpose",
    "account": "Ledger account",
    "transaction_kind": "Posting",
    "transaction_created_at": "Posted",
    "succeeded_at": "Succeeded",
    "settlement_at": "Settled",
    "recognition_at": "Earning evidence",
    "effective_at": "Recognised",
    "attempt_succeeded_at": "Captured",
    "has_hold": "On hold",
    "has_user_dispute": "Wassla dispute",
    "has_provider_dispute": "Provider dispute",
    "connected": "At connected account",
    "transit": "In bank transit",
    "exposed": "Externally committed",
    "markers": "Marks",
}

LEDGER_ACCOUNTS = {
    "provider_clearing": "Provider clearing",
    "traveler_payable": "Traveler payable",
    "platform_commission": "Platform share",
    "connect_funds": "Connected-account funds",
    "payout_in_transit": "Bank payout in transit",
    "sender_deposit": "Sender posting payments held",
    "deal_funds": "Delivery funds",
}

TRANSACTION_KINDS = {
    "customer_payment": "Customer payment",
    "deal_funding": "Delivery funding",
    "refund": "Refund",
    "payout": "Payout",
    "deposit_credit": "Posting payment credit",
    "settlement": "Settlement",
    "correction": "Correction",
}

PURPOSES = {
    "posting_deposit": "Posting payment",
    "boost": "Boost",
    "deal_balance": "Delivery payment",
}


def humanise(value) -> str:
    """A safe last resort for a key this module has no wording for."""

    text = str(value if value is not None else "").replace("_", " ").strip()
    return text[:1].upper() + text[1:] if text else "—"


_NOW = "As it stands now"
_NOW_ONLY = "As it stands now. The period does not change it"
_ONCE = "Never added again to what is owed or paid"

#: Every figure of the books in plain words: its name, what it counts, what it
#: leaves out and what dates it. Each says what `control_plane.definitions` says.
FIGURES = {
    "payout_attention": (
        "Payouts that need a person",
        "Each payout that needs somebody, once, with its main reason",
        "Normal waiting: delivery, the protection time and a Stripe balance on its way. "
        "Holds and disputes are not added twice",
        "As it stands now. Above 5,000 payouts, narrow the search",
    ),
    "payout_operations": (
        "All payout records",
        "Every payout that is not cancelled, paid ones included",
        "Cancelled payouts. This is neither money still owed nor what was paid in the period",
        _NOW,
    ),
    "gross_funded": (
        "Paid by senders",
        "Payments that were used for an order, before refunds",
        "Failed tries, money used for no order, and money only moved between orders "
        "(posting payment credit and boost)",
        "The day the money arrived",
    ),
    "net_funded": (
        "Paid by senders, less refunds",
        "Payments of the period less the finished refunds of the period",
        "Refunds of money used for no order, refunds not finished. Nothing is taken off twice",
        "Each payment on the day it arrived, each refund on the day it was returned. "
        "A period can be below zero",
    ),
    "recognized_revenue": (
        "Earned by Wassla",
        "Wassla’s share of deliveries that finished cleanly or were settled for good, "
        "and later corrections",
        "The traveler’s part, money that can still be refunded, and shares with no proof "
        "yet that the delivery closed",
        "The later of the day the share was written and the day the delivery finished "
        "or was settled",
    ),
    "pending_earnings": (
        "Not yet earned",
        "Wassla’s share of deliveries not finished or settled yet",
        "The share already earned",
        _NOW_ONLY,
    ),
    "traveler_outstanding": (
        "Owed to travelers",
        "Every traveler reward still owed, from the day the sender paid, money a bank "
        "sent back included",
        "Money already paid out, and zero balances. A cancelled or paid payout that "
        "still has a balance stays in",
        _NOW_ONLY,
    ),
    "payouts_settled": (
        "Paid to travelers",
        "Bank transfers confirmed as paid, and payments by hand that staff confirmed",
        "Transfers only sent or on their way, money sent back and corrections",
        "The day it was paid. A payment with no proof of that day is left out and shows "
        "on the books check",
    ),
    "payout_returns": (
        "Sent back by the bank",
        "Money that came back after it was written as paid",
        "Failures before payment, and transfers taken back from a Stripe account",
        "The day the return was written",
    ),
    "connected_funds": (
        "At travelers’ Stripe accounts",
        "Money Wassla’s records place at travelers’ Stripe accounts, still owed or "
        "recoverable, returns and take-backs included",
        "The balance Stripe itself reports, and money still on Wassla’s side",
        _NOW,
    ),
    "bank_in_transit": (
        "On its way to a bank",
        "Money that left a Stripe account and waits for the bank’s answer",
        "Money only moved to a Stripe account, and dinar payments by hand",
        _NOW,
    ),
    "externally_committed": (
        "Already committed outside Wassla",
        "Money still owed that was asked for at Stripe or a bank, or whose answer is not known",
        "Payments only prepared, and payouts paid in full. It overlaps the states and is "
        "never added to them",
        _NOW,
    ),
    "source_reserved": (
        "Sender money set aside for payouts",
        "Parts of sender payments set aside for payouts and not released",
        "Released parts. A part already paid out stays counted: it is not cash to spend",
        _NOW,
    ),
    "provider_disputes": (
        "Disputed at the payment provider",
        "The euro amount of each open, reviewed, warned or lost dispute",
        "Won and closed disputes. With no stored euro amount the total is incomplete, "
        "never converted at today’s rate",
        _NOW,
    ),
    "refunds_requested": (
        "Refunds asked for",
        "Refunds asked for and not started",
        "Refunds in any other state",
        _NOW,
    ),
    "refunds_processing": (
        "Refunds on their way",
        "Refunds started and not finished",
        "Refunds in any other state",
        _NOW,
    ),
    "refunds_failed": (
        "Failed refunds",
        "Refunds that failed",
        "Whether the sender is still owed that money: the records do not say",
        _NOW,
    ),
    "refunds_finalized": (
        "Returned to senders",
        "Refunds that finished",
        "Refunds asked for, on their way or failed",
        "The day it was returned",
    ),
    "refunds_applied": (
        "Returned from used payments",
        "Finished refunds of payments that had been used for an order",
        "Refunds of money used for no order, and refunds not finished",
        "The day it was returned",
    ),
    "refunds_outstanding": (
        "Still to return",
        "Refunds asked for or on their way",
        "Finished and failed refunds",
        _NOW,
    ),
    "deposits_collected": (
        "Posting payments received",
        "The part of what senders paid that was the posting payment",
        "Credits and moves between orders. It is part of what senders paid, not added to it",
        "The day the money arrived",
    ),
    "boost_commission": (
        "Wassla’s share of boosts",
        "Wassla’s share of the boost part of paid deliveries",
        "Everything else. It is part of Wassla’s share, not added to what senders paid",
        "The day it was written. It is earned at the same moment as the delivery fee",
    ),
    "deposits_credited": (
        "Posting payments put towards a delivery",
        "Posting payments moved to the delivery they belong to. No new money",
        _ONCE,
        "The day it was written",
    ),
    "deposits_held": (
        "Posting payments still held",
        "Posting payments not yet fully moved or returned",
        _ONCE,
        _NOW,
    ),
    "deposits_refunded": (
        "Posting payments returned",
        "Finished refunds of posting payments and boosts",
        _ONCE,
        "The day it was returned",
    ),
    "user_disputed_payouts": (
        "Owed, in a Wassla dispute",
        "Unpaid payouts with an open Wassla dispute, each once",
        _ONCE,
        _NOW,
    ),
    "provider_disputed_payouts": (
        "Owed, disputed at the provider",
        "Unpaid payouts with an open or lost dispute at the payment provider, each once",
        _ONCE,
        _NOW,
    ),
    "held_payouts": (
        "Owed, on hold",
        "Unpaid payouts under an active Finance hold, each once",
        _ONCE,
        _NOW,
    ),
    **{
        f"liability_{bucket}": (
            f"Owed: {label.lower()}",
            LIABILITY_HELP[bucket],
            "Amounts counted in another state, and nothing owed. Money at Stripe or with "
            "the bank is this same money, not more",
            _NOW,
        )
        for bucket, label in LIABILITY_LABELS.items()
    },
}


def figure_words(key, definition) -> tuple[str, str, str, str]:
    """``FIGURES`` for one figure; the server's own sentences for one it does not know."""

    if key in FIGURES:
        return FIGURES[key]
    definition = definition or {}
    return (
        definition.get("name") or humanise(key),
        definition.get("definition", ""),
        definition.get("exclusion", ""),
        definition.get("time_basis", ""),
    )
