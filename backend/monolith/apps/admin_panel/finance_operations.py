"""H5.2 — the Finance operations workspace.

H5 is a control plane and H5.1 rendered it faithfully: every published figure,
every comparison, every stated limit, on one page. That page is financially
correct and operationally unusable. It opens with ten filters, carries roughly
thirty equally-weighted figures and six tables, and buries the only two queues a
Finance operator actually works — the dinar transfers waiting for a person, and
the payouts that are stuck — three screens below the accounting.

This module does not change any of that arithmetic. It changes who each surface
is addressed to. Five destinations replace one page:

* **Overview** — what needs a person today, what is queued, three totals.
* **Payouts** — every payout, grouped by whether it is stuck, due, moving or done.
* **Manual DZD** — the dinar queue, which is the most human-sensitive workflow.
* **Refunds & disputes** — the exceptions, each naming who acts next.
* **Reconciliation** — H5.1's audit surface, intact, for the people who need it.

Three rules hold the financial boundary, inherited verbatim from H5.1 and
tightened by one:

* **No arithmetic on money.** An amount is shown only where H5 published that
  exact figure. A cohort spanning more than one published figure carries a
  count and no amount, because adding two of H5's amounts together would
  publish a total H5 did not.
* **Counts may be grouped.** H5's buckets and stages are disjoint by
  construction, and a count of rows is not a financial total. Cohort badges are
  sums of counts and nothing else.
* **Null is not zero, and read-only stays read-only.** Every view here is GET,
  and none of them reaches a service that can move money. `Pay now`, `Mark
  paid`, `Refund` and `Reverse` stay on the audited screens that own them.

The three payout lists (by hand, by Stripe, stopped) take their counts and totals from H5's
`rail_operations`, and their rows from the same payout query those are grouped from
(`Queries.payouts`), so a heading and its rows cannot disagree. One further read by payout id
(`_payouts_of`) gives each row its status, dates and holds, and, only for a role that may open
payouts, the traveler and the parcel. No amount comes from that read.
"""

from __future__ import annotations

from datetime import datetime

from django.conf import settings
from django.core.exceptions import ValidationError
from django.db import OperationalError
from django.db.models import F
from django.urls import reverse
from django.views.decorators.cache import never_cache
from django.views.decorators.http import require_GET

from apps.admin_panel import finance_dashboard_labels as words
from apps.core.admin_display import format_eur
from apps.core.templatetags.console import when
from apps.finance.control_plane.definitions import OPERATION_STAGES
from apps.finance.control_plane.filters import Scope
from apps.finance.control_plane.operations import build_operational_snapshot
from apps.finance.control_plane.snapshot import (
    FinanceSnapshotUnavailable,
    build_snapshot,
    consistent_read,
)
from apps.finance.models import Payout
from apps.parcels.projection import parcel_title

from .console_presenters import (
    age_label,
    build_table,
    datetime_cell,
    format_minor_amount,
    lead_cell,
    money_cell,
    text_cell,
)
from .console_records import next_step
from .console_views import _payout_state, _with_hold_counts
from .people_links import display_name
from .finance_dashboard import (
    SCOPE_FIELDS,
    _guard,
    _read_at,
    _render,
    default_mode,
    scope_params,
    value,
)
from .permissions import has_admin_permission, staff_member_required

#: The only query keys these pages own beyond H5's own scope. `cohort` selects a
#: tab and means nothing to H5, so it is carried through links but never reaches
#: `Scope.parse`, which refuses a filter it does not recognise rather than
#: answering a different question from the one that was asked.
PAGE_FIELDS = (*SCOPE_FIELDS, "cohort")


def _narrowed(params) -> bool:
    """Whether a filter leaves payouts out, so an empty list is not “there are none”."""

    keys = ("provider", "rail", "state", "held", "currency", "operation", "search")
    return any(params.get(key) for key in keys)


def _link(params, **overrides):
    """A URL query that keeps the operator's scope and their selected tab."""

    from urllib.parse import urlencode

    values = {key: params.get(key, "") for key in PAGE_FIELDS}
    values.update(overrides)
    return urlencode({key: item for key, item in values.items() if item})


def _payout_detail_url(pk: int, params, *, manual: bool) -> str:
    """Link a queue row to its payout with its environment and valid DZD cohort."""

    url = reverse("admin_console:payout-detail", args=[pk])
    cohort = params.get("cohort", "") if manual else ""
    query = _link(
        {"mode": params.get("mode", "")},
        cohort=cohort if cohort in {key for key, *_ in DZD_COHORTS} else "",
    )
    return f"{url}?{query}" if query else url


#: Query keys that belong to the page rather than to H5.
_PAGE_ONLY = ("cohort", "page", "page_size", "metric")


def _scope_only(params, **overrides):
    """The request's filters, minus this module's own keys.

    Unknown keys are deliberately left in rather than whitelisted away. H5
    refuses a filter it does not recognise and the operator is told, instead of
    being shown a different question's answer under the filters they thought
    they had set. The `QueryDict` is copied rather than flattened because
    `MultiValueDict` subclasses `dict` and stores lists — `{**params}` yields
    `["test"]` where `params["mode"]` yields `"test"` — and because H5's own
    repeated-filter check needs `getlist` to still be there.
    """

    values = params.copy()
    for key in _PAGE_ONLY:
        values.pop(key, None)
    for key, item in overrides.items():
        values[key] = item
    return values


# ---------------------------------------------------------------------------
# Operator language
# ---------------------------------------------------------------------------
#
# Presentation only. Nothing below renames a backend enum or restates a
# definition; it is the plainer register the operational surfaces speak, beside
# the accounting register the reconciliation page keeps. An operator settling a
# dinar transfer should not need to know what a rail is.

#: The three amounts the Overview leads with. H5's own definition sentence
#: stays available on the reconciliation surface, not on the card face.
HEADLINE = (
    ("gross_funded", "Paid by senders", "Funded through Wassla in this period"),
    ("recognized_revenue", "Earned by Wassla", "Platform revenue earned in this period"),
    ("traveler_outstanding", "Owed to travelers", "Outstanding now. Never Wassla’s"),
)

#: The stage names of a list's totals, where one heading spans more than one of H5's figures.
STAGES = {
    **words.STAGE_LABELS,
    # The words the rows themselves use, so a total and its rows read alike.
    "pre_delivery": "Not delivered yet",
    "protection": "Protection period",
    "awaiting_release": "Waiting for release",
    "disputed": "Frozen by a dispute",
    "claimed": "Claimed",
    "connected_funds": "At the Stripe account",
    "connected_balance_pending": "Stripe balance not yet available",
    "bank_processing": "Bank transfer starting",
    "bank_in_transit": "Sent to the bank",
    "transfer_committed_or_unknown": "Outcome not confirmed",
    "transfer_sent": "Sent, not confirmed",
    "failed_or_returned": "Returned by the bank",
    "settled": "Paid",
}

MANUAL_RAILS = ("manual_dzd", "manual_eur")

#: What "By Stripe" says when a link opens it for another way of paying.
OTHER_RAILS = {
    "manual": "paid by hand",
    "manual_dzd": "paid by hand in dinars",
    "manual_eur": "paid by hand in euros",
}

# ---------------------------------------------------------------------------
# Operational cohorts
# ---------------------------------------------------------------------------
#
# H5 publishes 25 operation stages and 11 exclusive liability buckets. Both are
# correct and both stay. Neither is a work queue: the operator's question is not
# "which bucket is this" but "is it stuck, is it mine, is it moving, or is it
# done". The cohorts are that question and nothing more — a pure regrouping in
# which every stage appears exactly once and no stage is dropped.

ATTENTION_STAGES = (
    "blocked_or_failed",
    "failed_or_returned",
    "held",
    "disputed",
    "blocked",
    "inconsistent",
)
READY_STAGES = ("waiting_for_finance", "claimed", "eligible", "scheduled")
MOVING_STAGES = (
    "transfer_processing",
    "transfer_sent",
    "processing",
    "connected_funds",
    "connected_balance_pending",
    "bank_processing",
    "bank_in_transit",
    "transfer_committed_or_unknown",
    "sent",
)
NOT_DUE_STAGES = ("pre_delivery", "protection", "awaiting_release")
PAID_STAGES = ("settled",)

#: `(key, label, stages)`: the tabs of "By Stripe" after "Open", which is all of them but the last.
PAYOUT_COHORTS = (
    ("attention", "Stopped", ATTENTION_STAGES),
    ("ready", "Ready", READY_STAGES),
    ("moving", "On the way", MOVING_STAGES),
    ("not_due", "Not due yet", NOT_DUE_STAGES),
    ("paid", "Paid", PAID_STAGES),
)

#: The tabs of "By hand" after "Open", in the order one payout travels them.
DZD_COHORTS = (
    ("waiting", "To send", ("waiting_for_finance",)),
    ("claimed", "Being sent", ("claimed", "transfer_processing")),
    ("sent", "Sent, not confirmed", ("transfer_sent",)),
    ("completed", "Paid", ("settled",)),
)

#: "Where payouts stand": H5's stages regrouped for one glance. Every stage but the
#: paid one is in exactly one column, so no payout that is still open is left out.
STAND_COLUMNS = (
    ("Not due yet", NOT_DUE_STAGES),
    ("Ready to send", ("waiting_for_finance", "eligible", "scheduled")),
    (
        "Being sent",
        ("claimed", *(s for s in MOVING_STAGES if s not in ("transfer_sent", "sent"))),
    ),
    ("Sent, not confirmed", ("transfer_sent", "sent")),
    ("Stuck", ATTENTION_STAGES),
)

#: `(rail, picture, name, what it means)`. The unclassified row shows only when it holds something.
STAND_ROWS = (
    ("manual_dzd", "bank", "Dinar, by hand", "Staff send it from the bank"),
    ("manual_eur", "bank", "Euro, by hand", "For banks Stripe does not reach"),
    ("stripe_eur", "again", "Euro, by Stripe", "Sent by itself. Staff only watch"),
    ("legacy_unclassified", "alert", "Unclassified method", "Older payouts with no stored method"),
)

#: The Overview's needs-attention list. Each row is one authoritative H5 value,
#: the words for it, who acts next, and how strongly it is drawn. `metric` reads
#: an H5 metric; `stage` reads rail-operations instead, and carries no amount
#: because it can span both payout methods.
ATTENTION = (
    {
        "key": "blocked",
        "metric": "liability_blocked",
        "label": "Payouts blocked or failed",
        "says": "Payment could not be made. The Traveler is still owed.",
        "owner": "Finance",
        "tone": "bad",
        "cohort": "attention",
    },
    {
        "key": "returned",
        "stage": "failed_or_returned",
        "label": "Payouts returned by the bank",
        "says": "The bank refused the payout or sent the money back.",
        "owner": "Finance",
        "tone": "bad",
        "cohort": "attention",
    },
    {
        "key": "refunds_failed",
        "metric": "refunds_failed",
        "label": "Refunds that failed to execute",
        "says": "Entitlement is unresolved. A person has to decide these.",
        "owner": "Finance",
        "tone": "bad",
        "exceptions": True,
    },
    {
        "key": "inconsistent",
        "metric": "liability_inconsistent",
        "label": "Payouts whose state and balance disagree",
        "says": "A reconciliation defect, not a work queue. Investigate before acting.",
        "owner": "Finance lead",
        "tone": "bad",
        "cohort": "attention",
    },
    {
        "key": "holds",
        "metric": "held_payouts",
        "label": "Payouts under a Finance hold",
        "says": "Finance froze these deliberately, and Finance has to clear them.",
        "owner": "Finance",
        "tone": "attn",
        "exceptions": True,
    },
    {
        "key": "disputes",
        "metric": "user_disputed_payouts",
        "label": "Payouts frozen by a Wassla dispute",
        "says": "The payout stays frozen until the dispute is resolved.",
        "owner": "Support / Ops",
        "tone": "attn",
        "exceptions": True,
    },
    {
        "key": "provider_disputes",
        "metric": "provider_disputed_payouts",
        "label": "Payouts touched by a provider dispute",
        "says": "Raised at the card network against the money that funded the delivery.",
        "owner": "Finance / Risk",
        "tone": "attn",
        "exceptions": True,
    },
)

#: Existing `AdminAuditLog` actions — the immutable record the console already
#: writes when an operator changes a payout or a refund. No new event is emitted
#: for this feed and no total is derived from it. Access events are deliberately
#: absent: a dashboard line naming who opened a Traveler's bank details is
#: surveillance, not finance activity.
ACTIVITY = {
    "payout.hold_opened": "Finance hold opened",
    "payout.hold_cleared": "Finance hold cleared",
    "payout.instruction_confirmed": "Payout instruction confirmed",
    "payout.instruction_amended": "Payout instruction amended",
    "payout.manually_completed": "Payout marked settled by hand",
    "payout.bank_payout_retry": "Bank payout retried",
    "payout.operation_flagged": "Payout flagged for recovery",
    "payout.reconcile_refreshed": "Payout refreshed against the provider",
    "payout.manual_instruction_created": "Manual payout claimed",
    "payout.manual_instruction_committed": "Manual transfer started",
    "payout.manual_preparation_released": "Manual transfer released",
    "payout.manual_transfer_sent": "Manual transfer receipt recorded",
    "payout.manual_transfer_settled": "Manual transfer attested as paid",
    "payout.manual_transfer_cancelled": "Manual transfer cancelled",
    "payout_evidence.uploaded": "Payout receipt uploaded",
    "payout_profile.reviewed": "Payout profile reviewed",
    "refund.requested": "Refund requested",
    "refund.manually_settled": "Refund settled by hand",
}

ACTIVITY_EXCLUDED = (
    "payout_evidence.viewed",
    "payout_profile.revealed",
    "payout_account.dashboard_opened",
)

PERIOD_CHOICES = words.PERIODS


# ---------------------------------------------------------------------------
# Scope
# ---------------------------------------------------------------------------


def _url(name):
    return reverse(f"admin_console:{name}")


def _scope_bar(params, scope, *, here, refine=()):
    """Three controls, not ten.

    Environment and the reference lookup are a form, because both are chosen or
    typed and then applied. The period is four links, because it is the control
    an operator changes most and a round trip through a submit button for it is
    a tax. Custom dates appear only once `custom` has been chosen.

    This is not the ten-control form folded into an accordion. The other seven
    controls are gone from here entirely; `refine` puts the two or three that
    mean something on a given queue next to that queue, and nowhere else.
    """

    period = params.get("period", "30d")
    # A refine control renders its own input, so it must not ALSO ride along as
    # a hidden field: `Scope.parse` refuses a filter submitted twice rather than
    # guessing which value was meant.
    visible = {
        "mode",
        "search",
        "period",
        "start",
        "end",
        *(name for name, *_ in refine),
    }
    return {
        "mode": params.get("mode", ""),
        "mode_label": words.MODES.get(params.get("mode", ""), "—"),
        "mode_help": words.MODE_HELP.get(params.get("mode", ""), ""),
        "mode_choices": tuple(words.MODES.items()),
        "period": period,
        "periods": [
            {
                "value": item,
                "label": label,
                "url": f"{here}?{_link(params, period=item, page='')}",
                "current": period == item,
            }
            for item, label in PERIOD_CHOICES
        ],
        "custom": period == "custom",
        "start": params.get("start", ""),
        "end": params.get("end", ""),
        "search": params.get("search", ""),
        # Everything the visible controls do not carry, so applying the form
        # never silently drops the tab or the queue filter already in force.
        "hidden": [
            (key, params.get(key, ""))
            for key in PAGE_FIELDS
            if key not in visible and params.get(key)
        ],
        "refine": [
            {
                "name": name,
                "label": label,
                "value": params.get(name, ""),
                "choices": choices,
            }
            for name, label, choices in refine
        ],
        "range_text": _range_text(scope),
        "action": here,
        "reset_url": here,
        "refresh_url": f"{here}?{_link(params)}",
    }


#: Contextual filters, per list. Each is a filter H5 already validates.
REFINE_HELD = (("held", "Holds and disputes", words.HELD_CHOICES),)
REFINE_EXCEPTIONS = (
    ("provider", "Paid by the sender through", (("", "All"), *words.PROVIDERS.items())),
)


def _range_text(scope):
    if scope is None:
        return ""
    from datetime import timedelta

    first = scope.start.date()
    last = (scope.end - timedelta(days=1)).date()
    if first == last:
        return first.strftime("%d %b %Y")
    return f"{first.strftime('%d %b %Y')} – {last.strftime('%d %b %Y')}"


# ---------------------------------------------------------------------------
# Cohorts
# ---------------------------------------------------------------------------


def _stage_index(snapshot, *, rail=None):
    """`rail_operations` keyed by stage, optionally narrowed to method(s)."""

    rails = None if rail is None else (rail,) if isinstance(rail, str) else tuple(rail)
    index = {}
    for row in snapshot["rail_operations"]:
        if rails is not None and row["rail"] not in rails:
            continue
        index.setdefault(row["operation_stage"], []).append(row)
    return index


def _cohort_rows(index, stages):
    return [row for stage in stages for row in index.get(stage, [])]


def _cohorts(snapshot, specs, *, rail=None, here="", params=None):
    """Cohort tabs: a count badge, and the H5 stages behind it.

    The badge adds counts, which H5's disjoint stages make safe. It never adds
    amounts — where a cohort covers more than one published figure the amount is
    simply absent, and the stages underneath carry their own.
    """

    index = _stage_index(snapshot, rail=rail)
    out = []
    for key, label, stages in specs:
        rows = _cohort_rows(index, stages)
        singular = rows[0] if len(rows) == 1 else None
        out.append(
            {
                "key": key,
                "label": label,
                "count": sum(row["count"] for row in rows),
                # An amount only where exactly one H5 figure backs the cohort.
                "amount": format_eur(singular["amount_eur_cents"]) if singular else "",
                "stages": [
                    {
                        "stage": row["operation_stage"],
                        "count": row["count"],
                        "amount": format_eur(row["amount_eur_cents"]),
                        "rail": row["rail"],
                        "dzd": _dzd_text(row),
                        "dzd_missing": row.get("dzd_missing_count") or 0,
                    }
                    for row in rows
                ],
                "url": f"{here}?{_link(params or {}, cohort=key, page='')}"
                if here
                else "",
            }
        )
    return out


def _dzd_text(row):
    if "amount_dzd" not in row:
        return ""
    amount = row.get("amount_dzd")
    return format_minor_amount(amount, 0, "DZD") if amount is not None else "Partial"


# ---------------------------------------------------------------------------
# The rows of a payout list
# ---------------------------------------------------------------------------

#: Rows under one heading; the rest are behind "Behind a figure".
LIST_LIMIT = 50

#: What a list takes from the control plane's payout query. No name is in it.
_ROW_COLUMNS = (
    "pk",
    "public_reference",
    "traveler_id",
    "deal__delivery_request__tracking_number",
    "rail",
    "operation_stage",
    "amount_eur_cents",
    "payout_amount_minor",
    "payout_amount_exponent",
    "has_hold",
    "has_user_dispute",
    "has_provider_dispute",
    "block_reason",
)


def _read_rows(queries, stages, *, rails=None):
    """These stages' payouts, the longest due first (the paid: the newest first).

    One more than a list shows, so it can say that there are more.
    """

    rows = queries.payouts.filter(operation_stage__in=stages).exclude(status="cancelled")
    if rails:
        rows = rows.filter(rail__in=rails)
    order = (
        ("-paid_at", "-pk")
        if stages == PAID_STAGES
        else (
            F("eligible_at").asc(nulls_last=True),
            F("deal__protection_ends_at").asc(nulls_last=True),
            "pk",
        )
    )
    return list(rows.order_by(*order).values(*_ROW_COLUMNS)[: LIST_LIMIT + 1])


def _groups(snapshot, queries, params, specs, *, rails=None, keep_empty=False):
    """One group per heading of a list: H5's count and figures, and the rows."""

    index = _stage_index(snapshot, rail=rails)
    groups = []
    for key, label, stages in specs:
        figures = sorted(
            _cohort_rows(index, stages),
            key=lambda row: (row["rail"], stages.index(row["operation_stage"])),
        )
        count = sum(row["count"] for row in figures)
        if not count and not keep_empty:
            continue
        rows = _read_rows(queries, stages, rails=rails) if count else []
        per_rail = [row["rail"] for row in figures]
        groups.append(
            {
                "key": key,
                "label": label,
                "count": count,
                "rows": rows[:LIST_LIMIT],
                "more": len(rows) > LIST_LIMIT,
                # H5's figures one by one, never added together.
                "figures": [
                    {
                        "stage": STAGES.get(row["operation_stage"])
                        or words.humanise(row["operation_stage"]),
                        "named": per_rail.count(row["rail"]) > 1,
                        "eur": format_eur(row["amount_eur_cents"]),
                        "dzd": _dzd_text(row),
                        "dzd_missing": row.get("dzd_missing_count") or 0,
                        "rows_url": _drilldown_url(
                            params,
                            stage=row["operation_stage"],
                            # H5 has no filter for the unclassified method.
                            rail=row["rail"] if row["rail"] != "legacy_unclassified" else None,
                        ),
                    }
                    for row in figures
                ],
            }
        )
    return groups


def _payouts_of(groups, *, named):
    """The one further read of a list, by the ids on screen: status, dates and holds; the
    travelers and parcels only for a role that may open payouts."""

    ids = [row["pk"] for group in groups for row in group["rows"]]
    related = ("deal", "traveler", "deal__delivery_request") if named else ("deal",)
    rows = _with_hold_counts(Payout.objects.filter(pk__in=ids)).select_related(*related)
    return {payout.pk: payout for payout in rows}


def _name(payout):
    return payout.traveler.full_name or payout.traveler.email


def _blocker(code):
    if not code or code == "connected_balance_pending":
        return ""
    from .console_manual_presenter import BLOCK_REASONS

    return BLOCK_REASONS.get(code, (words.humanise(code), ""))[0]


def _state_cell(raw, payout):
    """The register's words for the state, then every hold, dispute and block beside them."""

    state = _payout_state(
        payout,
        holds=payout.payout_holds + payout.deal_holds,
        stage=raw["operation_stage"],
    )
    also = [
        label
        for there, label in (
            (raw["has_user_dispute"], "Wassla dispute"),
            (raw["has_provider_dispute"], "Provider dispute"),
            (raw["has_hold"] and state["primary"] != "On hold", "Finance hold"),
        )
        if there
    ]
    blocker = _blocker(raw["block_reason"])
    if blocker and blocker != state["primary"]:
        also.append(blocker)
    return {**state, "secondary": " · ".join(filter(None, [state["secondary"], *also]))}


def _instruction(raw):
    """The dinars frozen for this payout, or nothing: never a conversion."""

    if raw["rail"] != "manual_dzd" or raw["payout_amount_minor"] is None:
        return ""
    return format_minor_amount(
        raw["payout_amount_minor"], raw["payout_amount_exponent"] or 0, "DZD"
    )


def _traveler_cell(raw, payout, url, *, named):
    reference = str(raw["public_reference"])[:8]
    if not named:
        return lead_cell(f"TR-{raw['traveler_id']}", reference, href="")
    return lead_cell(_name(payout), reference, href=url, person=payout.traveler)


def _parcel_cell(raw, payout, *, named):
    number = raw["deal__delivery_request__tracking_number"] or ""
    title = parcel_title(payout.deal.delivery_request) if named else ""
    return text_cell(title or number, number if title else "")


def _amount_cell(raw):
    eur = format_eur(raw["amount_eur_cents"])
    if dinars := _instruction(raw):
        return text_cell(dinars, f"{eur} in the books", kind="money")
    if raw["rail"] == "manual_dzd":
        return money_cell(raw["amount_eur_cents"], "No dinar amount stored")
    sent = raw["payout_amount_minor"]
    if raw["rail"] == "manual_eur" and sent is not None:
        return money_cell(
            sent,
            "In euros" if sent == raw["amount_eur_cents"] else f"{eur} in the books",
        )
    return money_cell(raw["amount_eur_cents"])


def _due_cell(payout, key, *, by_hand):
    ends = payout.deal.protection_ends_at
    if key in ("paid", "completed"):
        cell = datetime_cell(payout.paid_at)
    elif by_hand:
        since = payout.eligible_at
        cell = text_cell(age_label(since), when(since)) if since else text_cell("—")
    else:
        moment = ends if key == "not_due" else payout.eligible_at or ends
        cell = datetime_cell(moment) if moment else text_cell("Not known yet")
    return {**cell, "css": "k"}


#: The amount and time headings of each group of a list.
_HEADINGS = {
    "waiting": ("Send exactly", "Due for"),
    "claimed": ("Send exactly", "Due for"),
    "sent": ("Send exactly", "Due for"),
    "completed": ("Sent", "Paid"),
    "attention": ("Owed", "Would be due"),
    "ready": ("Owed", "Due since"),
    "moving": ("Owed", "Due since"),
    "not_due": ("Owed", "Due on"),
    "paid": ("Sent", "Paid"),
    "unclassified": ("Owed", "Due"),
}


def _row_url(raw, params, key, *, named):
    """The payout's own page; a row paid by hand keeps the tab to come back to."""

    if not named:
        return ""
    return _payout_detail_url(
        raw["pk"],
        {"mode": params.get("mode", ""), "cohort": key},
        manual=raw["rail"] in MANUAL_RAILS,
    )


def _add_tables(groups, payouts, params, *, named, by_hand=False):
    state = "State" if by_hand else "Where the money is"
    for group in groups:
        key = group["key"]
        amount, time = _HEADINGS[key]
        rows = []
        for raw in group["rows"]:
            payout = payouts[raw["pk"]]
            url = _row_url(raw, params, key, named=named)
            rows.append(
                {
                    "cells": (
                        _traveler_cell(raw, payout, url, named=named),
                        _parcel_cell(raw, payout, named=named),
                        _amount_cell(raw),
                        _due_cell(payout, key, by_hand=by_hand),
                        _state_cell(raw, payout),
                    )
                }
            )
        group["table"] = build_table(("Traveler", "Parcel", amount, time, state), rows)


def _may_act(user, params):
    """A navy "next" block: only for who may open the payout, in this deployment's money."""

    return has_admin_permission(user, "view_payouts") and params.get("mode") == default_mode()


def _send_next(groups, payouts, params, *, user):
    """The payout to send by hand that has been due longest, among those that can be sent."""

    if not (_may_act(user, params) and has_admin_permission(user, "settle_payouts")):
        return None
    waiting = next((group for group in groups if group["key"] == "waiting"), None)
    for place, raw in enumerate(waiting["rows"] if waiting else ()):
        dinars = _instruction(raw)
        if raw["block_reason"] or (
            raw["rail"] == "manual_dzd"
            and not (settings.PAYOUT_DZD_EXECUTION_ENABLED and dinars)
        ):
            continue
        payout = payouts[raw["pk"]]
        due = ""
        if payout.eligible_at:
            due = f"Due for {age_label(payout.eligible_at)}"
            if place == 0 and waiting["count"] > 1:
                due += f", the longest of the {waiting['count']}"
            due += ". "
        return next_step(
            "wallet",
            f"Send {dinars or format_eur(raw['amount_eur_cents'])} to {_name(payout)}",
            f"{due}Nobody has claimed it yet.",
            ("Open the payout", _row_url(raw, params, "waiting", named=True)),
        )
    return None


# ---------------------------------------------------------------------------
# Recent activity
# ---------------------------------------------------------------------------


def _drilldown_url(params, *, stage, rail=None):
    """The H5 drilldown for one stage — the ledger view of the same rows.

    A list shows the first fifty and says so. Everything beyond that, and every
    column a reconciler needs and an operator does not, stays on the drilldown
    the control plane already publishes.
    """

    overrides = {"metric": "payout_operations", "operation": stage}
    if rail:
        overrides["rail"] = rail
    return f"{_url('finance-rows')}?{_scope_only(params, **overrides).urlencode()}"


def _activity(limit=6, *, mode="test"):
    """The last few finance actions, from the console's own immutable log.

    If the log cannot be read the feed is omitted rather than faked; it is
    context, and no page depends on it.
    """

    try:
        from .models import AdminAuditLog
        from django.db.models import CharField, Exists, OuterRef, Q
        from django.db.models.functions import Cast
        from apps.finance.models import PaymentRefund, Payout

        def targets(model):
            return (
                model.objects.filter(provider_mode=mode)
                .annotate(audit_id=Cast("pk", CharField()))
                .filter(audit_id=OuterRef("target_id"))
            )

        entries = list(
            AdminAuditLog.objects.filter(action__in=tuple(ACTIVITY))
            .annotate(
                payout_in_mode=Exists(targets(Payout)),
                refund_in_mode=Exists(targets(PaymentRefund)),
            )
            .filter(
                Q(target_type="finance.payout", payout_in_mode=True)
                | Q(target_type="finance.paymentrefund", refund_in_mode=True)
            )
            .exclude(action__in=ACTIVITY_EXCLUDED)
            .select_related("actor")
            .order_by("-created_at")[:limit]
        )
    except Exception:  # pragma: no cover - the feed must never break a page
        return []
    rows = []
    for entry in entries:
        label = ACTIVITY.get(entry.action) or words.humanise(entry.action)
        rows.append(
            {
                "at": entry.created_at,
                "title": label,
                "text": " · ".join(
                    part for part in (entry.reference, display_name(entry.actor)) if part
                ),
            }
        )
    return rows


# ---------------------------------------------------------------------------
# View models
# ---------------------------------------------------------------------------


def build_overview(snapshot, params, scope, *, user):
    """Five zones. Nothing on this page can move money."""

    metrics = snapshot["metrics"]
    index = _stage_index(snapshot)
    payouts_url = _url("finance-payouts")
    exceptions_url = _url("finance-exceptions")

    attention = []
    payout_attention = snapshot.get("payout_attention")
    owner_words = {
        "traveler": ("Traveler action required", "Traveler"),
        "finance": ("Finance review required", "Finance"),
        "provider": ("Provider action required", "Provider"),
        None: ("Payout review required", ""),
    }
    for group in (payout_attention or {}).get("groups", []):
        label, owner = owner_words[group["attention_owner"]]
        attention.append(
            {
                "label": label,
                "owner": owner,
                "count": group["count"],
                "says": "Review the payout’s next required action.",
                "tone": "bad",
                "amount": "",
                "url": f"{_url('finance-rows')}?{_link(params, metric='payout_attention', operation='', page='')}",
            }
        )
    for spec in ATTENTION:
        # Payout groups above are exclusive. Refund executions are independent
        # issues and never added to the unique payout headline.
        if spec["key"] != "refunds_failed":
            continue
        if "metric" in spec:
            entry = metrics.get(spec["metric"])
            if entry is None:
                continue
            count = entry.get("count") or 0
            reading = value(entry, spec["metric"])
            amount = reading["text"] if reading["available"] else ""
        else:
            rows = index.get(spec["stage"], [])
            count = sum(row["count"] for row in rows)
            # Spans both payout methods, so H5 published no single amount for
            # it and this row deliberately carries none.
            amount = ""
        if not count:
            continue
        target = exceptions_url if spec.get("exceptions") else payouts_url
        attention.append(
            {
                **spec,
                "count": count,
                "amount": amount,
                "url": f"{target}?{_link(params, cohort=spec.get('cohort', ''), page='')}",
            }
        )

    # Payout-method reviews are not an H5 metric and deliberately are not one:
    # a submitted CCP profile is not money, it has no amount, and the control
    # plane publishes no figure for it. It is here because it is the one thing
    # on this page that is *only* solvable by a person, and because before J1.2
    # a Traveler could submit a payout destination and nothing anywhere told
    # Finance it existed.
    #
    # Two properties of that make it safe to put beside H5's figures. It costs
    # one indexed query, and it runs *after* `build_snapshot` has returned — so
    # it is outside the page's REPEATABLE READ snapshot and carries no amount,
    # which is why it can be a count without claiming to have been read at the
    # same instant as the money. It is also not environment-scoped, because a
    # payout method is not a provider object and has no test/live mode; the row
    # says nothing about an environment for the same reason.
    from .console_payout_reviews import awaiting_review_count

    if has_admin_permission(user, "review_payout_profiles") and (
        awaiting := awaiting_review_count()
    ):
        attention.insert(
            0,
            {
                "key": "payout_reviews",
                "label": "Payout methods awaiting approval",
                "says": "No payment by hand until approved. This queue covers all environments.",
                "owner": "Finance",
                "tone": "bad",
                "count": awaiting,
                "amount": "",
                "url": _url("payout-reviews"),
            },
        )

    waiting = _cohort_rows(
        _stage_index(snapshot, rail="manual_dzd"), ("waiting_for_finance",)
    )
    queues = [
        {"picture": picture, "label": label, "url": reverse(route) + query}
        for picture, label, route, capabilities, query in (
            (
                "card",
                "Unresolved payments",
                "admin_console:payments",
                ("view_payment_attempts", "view_payment_orders"),
                f"?attention=1&{_link({'mode': params['mode']})}",
            ),
            (
                "refund",
                "Manual refunds",
                "admin_console:refunds",
                ("issue_refunds", "settle_manual_refunds"),
                f"?manual=1&{_link({'mode': params['mode']})}",
            ),
            (
                "bank",
                "Payout method reviews · all environments",
                "admin_console:payout-reviews",
                ("review_payout_profiles",),
                "",
            ),
        )
        if any(has_admin_permission(user, cap) for cap in capabilities)
    ]
    queues += [
        {
            "picture": "scales",
            "label": "Refunds, holds and disputes",
            "url": f"{exceptions_url}?{_link(params, cohort='', page='')}",
        },
        {
            "picture": "wallet",
            "label": "Payouts by Stripe",
            "url": f"{payouts_url}?{_link(params, cohort='', page='')}",
        },
    ]
    return {
        "attention": attention,
        "attention_total": payout_attention["count"]
        if payout_attention is not None
        else None,
        "attention_available": payout_attention is not None
        and payout_attention.get("status") == "available",
        "stand_columns": [label for label, _ in STAND_COLUMNS],
        "stand": _stand(snapshot, params),
        "headline": [
            {
                "key": key,
                "label": label,
                "says": says,
                "value": value(metrics[key], key),
            }
            for key, label, says in HEADLINE
            if key in metrics
        ],
        # H5's one figure for this method and stage; never a sum of its own.
        "to_send_dzd": _dzd_text(waiting[0]) if waiting else "",
        "activity": _activity(mode=params.get("mode", "test"))
        if has_admin_permission(user, "view_audit_log")
        else [],
        "queues": queues,
        "reconciliation_url": f"{_url('finance-reconciliation')}?{_link(params, cohort='', page='')}",
    }


def _stand_url(rail, stages, params):
    """The page that holds these payouts: one tab if it holds them all, else the method's list."""

    if rail == "manual_dzd":
        for key, *_, members in DZD_COHORTS:
            if stages <= set(members):
                return f"{_url('finance-dzd')}?{_link(params, cohort=key, page='')}"
    cohort = next(
        (key for key, *_, members in PAYOUT_COHORTS if stages <= set(members)), ""
    )
    return f"{_url('finance-payouts')}?{_link(params, rail=rail, cohort=cohort, page='')}"


def _stand(snapshot, params):
    """Open payouts by method and by how far they are. Counts only."""

    rows = []
    for rail, picture, name, says in STAND_ROWS:
        index = _stage_index(snapshot, rail=rail)
        unclassified = rail == "legacy_unclassified"
        cells = []
        for label, stages in STAND_COLUMNS:
            found = _cohort_rows(index, stages)
            count = sum(row["count"] for row in found)
            url = ""
            if count and not unclassified:
                url = _stand_url(rail, {row["operation_stage"] for row in found}, params)
            cells.append({"label": label, "count": count, "url": url})
        if unclassified:
            # No queue of its own: it is investigated on the reconciliation page.
            if not any(cell["count"] for cell in cells):
                continue
            url = f"{_url('finance-reconciliation')}?{_link(params, cohort='', page='')}"
        elif rail == "manual_dzd":
            url = f"{_url('finance-dzd')}?{_link(params, cohort='', page='')}"
        else:
            url = f"{_url('finance-payouts')}?{_link(params, rail=rail, cohort='', page='')}"
        rows.append(
            {"picture": picture, "name": name, "says": says, "url": url, "cells": cells}
        )
    return rows


def _list_links(user):
    """The lists that need no total, for when the figures cannot be read."""

    return [
        {"picture": picture, "label": label, "url": _url(route)}
        for picture, label, route, capabilities in (
            ("card", "All payments", "payments", ("view_payment_attempts", "view_payment_orders")),
            ("wallet", "All payouts", "payouts", ("view_payouts",)),
            ("refund", "All refunds", "refunds", ("issue_refunds", "settle_manual_refunds")),
            ("bank", "Payout methods", "payout-reviews", ("review_payout_profiles",)),
        )
        if any(has_admin_permission(user, cap) for cap in capabilities)
    ]


def _stage_tabs(cohorts, *, here, params, selected, done):
    """"Open" (every tab but the finished one, counts only) and then the cohorts."""

    still_open = sum(row["count"] for row in cohorts if row["key"] != done)
    tabs = [
        {"key": "open", "label": "Open", "count": still_open,
         "url": f"{here}?{_link(params, cohort='', page='')}"},
        *cohorts,
    ]
    return [{**tab, "current": tab["key"] == selected} for tab in tabs], still_open


def _shown(specs, selected, *, done):
    """The headings of a list: every open cohort, or the one asked for."""

    return tuple(
        spec for spec in specs
        if (spec[0] != done if selected == "open" else spec[0] == selected)
    )


def _requested(requested, specs, *more):
    return requested if requested in {key for key, *_ in specs} | set(more) else "open"


def _stopped_next(groups, payouts, params, *, still_open):
    """The first stopped payout by Stripe, said with its reason."""

    stopped = next((group for group in groups if group["key"] == "attention"), None)
    if not stopped or not stopped["rows"]:
        return None
    raw = stopped["rows"][0]
    payout = payouts[raw["pk"]]
    state = _state_cell(raw, payout)
    count = stopped["count"]
    said = f"{_name(payout)}’s {format_eur(raw['amount_eur_cents'])}: {state['primary']}."
    if state["secondary"]:
        said += f" {state['secondary']}."
    if count > 1:
        said = f"Start with {said}"
    if still_open > count:
        said += " Stripe sends the others by itself."
    return next_step(
        "wallet",
        "One payout is stopped" if count == 1 else f"{count} payouts are stopped",
        said,
        ("Open the payout", _row_url(raw, params, "attention", named=True)),
    )


def build_payouts(snapshot, params, scope, *, user, requested, queries=None):
    """Payouts sent by Stripe; another way of paying only when a link asks for it."""

    here = _url("finance-payouts")
    rail = params.get("rail", "")
    rails = None if rail else ("stripe_eur",)
    cohorts = _cohorts(snapshot, PAYOUT_COHORTS, rail=rails, here=here, params=params)
    selected = _requested(requested, PAYOUT_COHORTS, "unclassified")
    stages, still_open = _stage_tabs(
        cohorts, here=here, params=params, selected=selected, done="paid"
    )
    specs = _shown(PAYOUT_COHORTS, selected, done="paid")
    if selected == "unclassified":
        specs = (("unclassified", "No stored payout method", OPERATION_STAGES),)
        rails = ("legacy_unclassified",)
    groups = _groups(
        snapshot, queries, params, specs, rails=rails, keep_empty=selected != "open"
    )
    named = has_admin_permission(user, "view_payouts")
    payouts = _payouts_of(groups, named=named)
    _add_tables(groups, payouts, params, named=named)
    return {
        "stages": stages,
        "selected": selected,
        "groups": groups,
        "next": _stopped_next(groups, payouts, params, still_open=still_open)
        if rail in ("", "stripe_eur") and _may_act(user, params)
        else None,
        # An old method belongs to no list, so its payouts are counted and linked here.
        "unclassified": 0
        if selected == "unclassified"
        else sum(
            row["count"]
            for row in snapshot["rail_operations"]
            if row["rail"] == "legacy_unclassified"
        ),
        "unclassified_url": f"{here}?{_link(params, cohort='unclassified', page='')}",
        "other_rail": OTHER_RAILS.get(rail, ""),
        "stripe_url": f"{here}?{_link(params, rail='', cohort='', page='')}",
        "rows_url": f"{_url('finance-rows')}?"
        + _scope_only(
            params, metric="payout_operations", rail=rail or "stripe_eur"
        ).urlencode(),
        "dzd_url": f"{_url('finance-dzd')}?{_link({'mode': params['mode']}, rail='manual_dzd')}",
        "manual_eur_url": f"{here}?{_link({'mode': params['mode']}, rail='manual_eur')}",
        "accounts_url": f"{reverse('admin_console:payout-accounts')}?{_link({'mode': params['mode']})}"
        if has_admin_permission(user, "view_finance_summary")
        else "",
        "register_url": f"{reverse('admin_console:payouts')}?{_link({'mode': params['mode']})}"
        if has_admin_permission(user, "view_payouts")
        else "",
    }


#: What a heading's total is, on the by-hand list.
DZD_VERBS = {"waiting": "to send", "claimed": "to send", "sent": "sent", "completed": "paid"}


def build_dzd(snapshot, params, scope, *, user, requested, queries=None):
    """Payouts a person sends from the bank, in dinars or in euros."""

    here = _url("finance-dzd")
    cohorts = _cohorts(
        snapshot, DZD_COHORTS, rail=MANUAL_RAILS, here=here, params=params
    )
    selected = _requested(requested, DZD_COHORTS)
    stages, _ = _stage_tabs(
        cohorts, here=here, params=params, selected=selected, done="completed"
    )
    groups = _groups(
        snapshot, queries, params, _shown(DZD_COHORTS, selected, done="completed"),
        rails=MANUAL_RAILS, keep_empty=selected != "open",
    )
    for group in groups:
        group["verb"] = DZD_VERBS[group["key"]]
    named = has_admin_permission(user, "view_payouts")
    payouts = _payouts_of(groups, named=named)
    _add_tables(groups, payouts, params, named=named, by_hand=True)
    # Blocked, held and disputed manual payouts are not one of the queue
    # cohorts and must not be quietly missing from the page either.
    index = _stage_index(snapshot, rail=MANUAL_RAILS)
    stuck = _cohort_rows(index, ATTENTION_STAGES)
    rail = params.get("rail", "")
    return {
        "stages": stages,
        "selected": selected,
        "groups": groups,
        "next": _send_next(groups, payouts, params, user=user),
        "stuck": sum(row["count"] for row in stuck),
        "stuck_url": f"{_url('finance-exceptions')}?{_link(params, rail='manual', cohort='', page='')}",
        "only": OTHER_RAILS[rail] if rail in MANUAL_RAILS else "",
        "all_url": f"{here}?{_link(params, rail='', page='')}",
        "execution_enabled": settings.PAYOUT_DZD_EXECUTION_ENABLED,
    }


#: Who moves a stopped payout on when no dispute says so: ``(who, what they do)``.
WHO_ACTS = {
    "held": ("Finance", "Clears the hold"),
    "failed_or_returned": ("Finance", "Checks the bank’s answer"),
    "inconsistent": ("Finance lead", "Investigates first"),
}


def _who_acts(raw):
    if raw["has_user_dispute"]:
        return "Support / Ops", "Decides the dispute"
    if raw["has_provider_dispute"]:
        return "Finance / Risk", "Follows the card network"
    return WHO_ACTS.get(raw["operation_stage"], ("Finance", "Reviews the payout"))


def _stopped(snapshot, queries, params, *, user):
    """The stopped payouts themselves, whatever way they are paid."""

    groups = _groups(
        snapshot, queries, params,
        (("attention", "Why they are stopped", ATTENTION_STAGES),), keep_empty=True,
    )
    named = has_admin_permission(user, "view_payouts")
    payouts = _payouts_of(groups, named=named)
    disputes_url = (
        f"{reverse('admin_console:disputes')}?{_link({'mode': params['mode']})}"
        if has_admin_permission(user, "view_disputes")
        else ""
    )
    rows, first = [], None
    for raw in groups[0]["rows"]:
        payout = payouts[raw["pk"]]
        url = _row_url(raw, params, "attention", named=named)
        state = _state_cell(raw, payout)
        who, does = _who_acts(raw)
        amount = format_eur(raw["amount_eur_cents"])
        if first is None and _may_act(user, params):
            first = next_step(
                "wallet",
                f"{amount} to {_name(payout)} is stopped",
                f"{state['primary']}. {who} acts next.",
                ("Open the payout", url),
            )
        how = _instruction(raw) or {
            "stripe_eur": "By Stripe", "manual_dzd": "By hand", "manual_eur": "By hand",
        }.get(raw["rail"], "No stored method")
        rows.append(
            {
                "cells": (
                    _traveler_cell(raw, payout, url, named=named),
                    _parcel_cell(raw, payout, named=named),
                    money_cell(raw["amount_eur_cents"], how),
                    state,
                    text_cell(who, does, href=disputes_url if raw["has_user_dispute"] else ""),
                )
            }
        )
    groups[0]["table"] = build_table(
        ("Traveler", "Parcel", "Owed", "Reason", "Who acts next"), rows
    )
    # A link may arrive here already narrowed; the page says to what.
    only = " and ".join(
        filter(
            None,
            (
                {
                    "true": "held or disputed",
                    "disputed": "in a dispute",
                    "false": "neither held nor disputed",
                }.get(params.get("held")),
                {**OTHER_RAILS, "stripe_eur": "paid by Stripe"}.get(params.get("rail")),
            ),
        )
    )
    return {
        "stopped": groups[0],
        "next": first,
        "only": only,
        "all_url": f"{_url('finance-exceptions')}?{_link(params, held='', rail='', page='')}",
    }


def build_exceptions(snapshot, params, scope, *, user):
    """Refunds, holds and disputes, each naming who acts next."""

    metrics = snapshot["metrics"]

    def read(key):
        entry = metrics.get(key)
        return value(entry, key) if entry is not None else None

    refunds = [
        {
            "key": key,
            "label": label,
            "says": says,
            "owner": owner,
            "tone": tone,
            "value": read(key),
        }
        for key, label, says, owner, tone in (
            (
                "refunds_failed",
                "Failed to execute",
                "The refund could not be sent and entitlement is unresolved.",
                "Finance",
                "bad",
            ),
            (
                "refunds_requested",
                "Requested",
                "Raised and not yet sent to the provider.",
                "Finance",
                "attn",
            ),
            (
                "refunds_processing",
                "Processing",
                "With the provider. Nobody is blocked.",
                "Provider",
                "",
            ),
            (
                "refunds_finalized",
                "Finalised in this period",
                "Complete. Shown as history, not as work.",
                "—",
                "ok",
            ),
        )
        # Zero is not an exception. A lifecycle stage with nothing in it is
        # filed as silence, not as a card that has to be read every morning.
        if (read(key) or {}).get("count")
    ]
    blocks = [
        {
            "key": key,
            "label": label,
            "says": says,
            "owner": owner,
            "tone": tone,
            "url": url,
            "value": read(key),
        }
        for key, label, says, owner, tone, url in (
            (
                "held_payouts",
                "Finance hold",
                "Finance froze the payout deliberately. It stays frozen until Finance clears it.",
                "Finance",
                "attn",
                f"{_url('finance-exceptions')}?{_link(params, held='true', cohort='', page='')}",
            ),
            (
                "user_disputed_payouts",
                "Wassla dispute",
                "A dispute inside Wassla freezes the payout. Support or Ops owns the outcome.",
                "Support / Ops",
                "attn",
                f"{reverse('admin_console:disputes')}?{_link({'mode': params['mode']})}"
                if has_admin_permission(user, "view_disputes")
                else "",
            ),
            (
                "provider_disputed_payouts",
                "Provider dispute",
                "Raised at the card network against the money that funded the Delivery.",
                "Finance / Risk",
                "attn",
                f"{_url('finance-exceptions')}?{_link(params, held='disputed', cohort='', page='')}",
            ),
        )
        if (read(key) or {}).get("count")
    ]
    recover = read("provider_disputes")
    return {
        # Only what a flag of its own answers: a stage hides the reasons behind a dispute or a hold.
        # Under a filter “none” would only mean none among those shown, so nothing is claimed.
        "checked": [] if _narrowed(params) else [
            label
            for label, key in (
                ("Finance hold", "held_payouts"),
                ("Dispute in Wassla", "user_disputed_payouts"),
                ("Payment dispute at the card network", "provider_disputed_payouts"),
                ("Refund that failed", "refunds_failed"),
            )
            if (entry := read(key)) is not None and not entry["count"]
        ],
        "refunds": refunds,
        "blocks": blocks,
        "blocks_open": any(row["value"]["count"] for row in blocks),
        "recover": recover,
        "refunds_url": f"{reverse('admin_console:refunds')}?{_link({'mode': params['mode']})}"
        if any(has_admin_permission(user, cap) for cap in ("issue_refunds", "settle_manual_refunds"))
        else "",
        "disputes_url": f"{reverse('admin_console:disputes')}?{_link({'mode': params['mode']})}"
        if has_admin_permission(user, "view_disputes")
        else "",
        "payments_url": f"{reverse('admin_console:payments')}?{_link({'mode': params['mode']})}"
        if any(has_admin_permission(user, cap) for cap in ("view_payment_orders", "view_payment_attempts"))
        else "",
    }


def build_reconciliation(snapshot, params, scope):
    """H5.1's audit surface, intact.

    Nothing was weakened to move it here. Every comparison, every difference,
    every mismatched-row count, ledger conservation, the data issues, the
    warnings, the provenance and the metric dictionary are all still on this
    page; they have simply stopped competing with a work queue for the same
    screen. The register stays technical because the reader is a Finance lead,
    a CFO, an auditor, or an engineer in the middle of an investigation.
    """

    integrity = snapshot["integrity"]
    title, tone, summary = words.INTEGRITY_STATES.get(
        integrity["status"], (words.humanise(integrity["status"]), "mute", "")
    )
    comparisons = [
        {
            "key": key,
            "label": words.COMPARISON_LABELS.get(key) or words.humanise(key),
            "help": words.COMPARISON_HELP.get(key, ""),
            "reported": format_eur(row["reported_eur_cents"]),
            "authority": format_eur(row["authority_eur_cents"]),
            "difference": format_eur(row["difference_eur_cents"]),
            "row_mismatches": row["row_mismatches"],
            "agrees": not row["difference_eur_cents"] and not row["row_mismatches"],
        }
        for key, row in integrity["comparisons"].items()
    ]
    blocks = snapshot["providers"]
    providers = [
        words.PROVIDERS.get(name) or words.humanise(name) for name in blocks
    ]
    provider_rows = [
        {
            "label": label,
            "hint": hint,
            "values": [
                (name, value(block[key], key))
                for name, block in zip(providers, blocks.values())
            ],
        }
        for key, label, hint in (
            ("gross_funded", "Funded through this provider", "In this period"),
            ("refunds_outstanding", "Refunds outstanding", "Now"),
            ("refunds_finalized", "Refunds finalised in this period", ""),
            ("source_reserved", "Funding reserved against payouts", ""),
        )
        if blocks and all(key in block for block in blocks.values())
    ]
    balances = [
        (
            name,
            format_eur(block["balance"]["amount"])
            if block["balance"]["status"] == "available"
            else "Provider-reported balance unavailable",
        )
        for name, block in zip(providers, blocks.values())
    ]
    provider_costs = snapshot.get("provider_costs") or {}
    categories = snapshot.get("revenue_categories") or {}
    metrics = snapshot["metrics"]
    buckets = [
        {
            "bucket": bucket,
            "label": words.LIABILITY_LABELS.get(bucket) or words.humanise(bucket),
            "help": words.LIABILITY_HELP.get(bucket, ""),
            "value": value(metrics[f"liability_{bucket}"], f"liability_{bucket}"),
            "tone": "bad" if bucket == "inconsistent" else "",
        }
        for bucket in words.LIABILITY_ORDER
        if f"liability_{bucket}" in metrics
    ]
    split = [
        {
            "rail": words.RAILS.get(row["rail"]) or words.humanise(row["rail"]),
            "bucket": words.LIABILITY_LABELS.get(row["bucket"])
            or words.humanise(row["bucket"]),
            "funding": words.FUNDING_MIX.get(row["funding_mix"])
            or words.humanise(row["funding_mix"]),
            # H5 totals the amount to send for dinars only (`payout_groups`). A euro
            # payout by hand has one too, so say it is not totalled, never "not needed".
            "to_send": {"manual_dzd": "", "manual_eur": "Not totalled here"}.get(
                row["rail"], "Not needed"
            ),
            "value": value(row, "traveler_outstanding"),
        }
        for row in snapshot["payouts"]
    ]
    return {
        "verdict": {
            "status": integrity["status"],
            "title": title,
            "tone": tone,
            "summary": summary,
        },
        "comparisons": comparisons,
        "disagreeing": sum(not row["agrees"] for row in comparisons),
        "outstanding": value(metrics["traveler_outstanding"], "traveler_outstanding"),
        "unbalanced": integrity["unbalanced_transaction_count"],
        "warnings": [
            words.WARNING_LABELS.get(code) or words.humanise(code)
            for code in integrity["warnings"]
        ],
        "data_issues": [
            {
                "label": words.DATA_ISSUE_LABELS.get(key) or words.humanise(key),
                "count": count,
            }
            for key, count in integrity["data_issues"].items()
            if count
        ],
        "attributed_legacy_entries": integrity.get(
            "source_attributed_legacy_entry_count", 0
        ),
        "provenance": [
            {"label": words.humanise(key), **row}
            for key, row in (integrity.get("provenance") or {}).items()
        ],
        "revenue_basis": words.humanise(integrity.get("revenue_basis", "")),
        "provider_cash": words.humanise(
            integrity.get("provider_cash_reconciliation", "")
        ),
        "buckets": buckets,
        "split": split,
        "providers": providers,
        "provider_rows": provider_rows,
        "balances": balances,
        "provider_costs_available": provider_costs.get("status") == "available",
        "provider_costs_text": (
            format_eur(provider_costs.get("amount_eur_cents"))
            if provider_costs.get("status") == "available"
            else "Not available"
        ),
        "revenue_categories_available": categories.get("status") == "available",
        "revenue_categories_reason": categories.get("reason", ""),
        "definitions": sorted(
            (
                {"key": key, "label": words.definition_text(row["name"]), **row,
                 **{field: words.definition_text(row[field])
                    for field in ("definition", "exclusion", "time_basis")}}
                for key, row in snapshot["definitions"].items()
            ),
            key=lambda row: row["label"],
        ),
        "snapshot": {
            "as_of": _read_at(snapshot["as_of"]),
            "version": snapshot["definition_version"],
            "timezone": snapshot["reporting_timezone"],
            "balance_basis": snapshot["balance_basis"],
            "provider_semantics": snapshot["provider_filter_semantics"].replace(
                "any-source Deal cohort", "delivery cohort with any source"
            ),
            "limitations": snapshot["limitations"],
        },
    }


# ---------------------------------------------------------------------------
# Views
# ---------------------------------------------------------------------------


def _page(
    request,
    template,
    *,
    title,
    current,
    build,
    refine=(),
    context=None,
    status_on_error=400,
    operational_metrics=None,
    include_rail_operations=False,
    include_payout_attention=False,
):
    """One bounded snapshot per view, and one shape for every failure."""

    _guard(request)
    params = scope_params(request)
    base = {
        **(context or {}),
        "title": title,
        "scope": _scope_bar(params, None, here=_url(current), refine=refine),
    }
    try:
        scope = Scope.parse(_scope_only(params))
    except ValidationError as exc:
        return _render(
            request,
            template,
            {**base, "errors": list(exc.messages)},
            status=status_on_error,
        )
    try:
        if operational_metrics is None:
            snapshot = build_snapshot(scope)
            page_body = build(snapshot, params, scope)
        else:
            # One short consistent snapshot covers the counts and the bounded
            # first rows displayed together.  Reconciliation remains the only
            # page that evaluates the comprehensive accounting snapshot.
            with consistent_read():
                snapshot, queries = build_operational_snapshot(
                    scope,
                    metric_names=operational_metrics,
                    include_rail_operations=include_rail_operations,
                    include_payout_attention=include_payout_attention,
                )
                page_body = build(snapshot, params, scope, queries)
    except (OperationalError, FinanceSnapshotUnavailable):
        return _render(
            request,
            template,
            {
                **base,
                "scope": _scope_bar(params, scope, here=_url(current), refine=refine),
                "unavailable": True,
            },
            status=503,
        )
    return _render(
        request,
        template,
        {
            **base,
            "scope": _scope_bar(params, scope, here=_url(current), refine=refine),
            "in_legacy_mode": scope.mode == "legacy_unknown",
            "legacy_url": f"{_url(current)}?{_link(params, mode='legacy_unknown')}",
            "narrowed": _narrowed(params),
            "as_of": _read_at(snapshot["as_of"]),
            # The same moment for the lists, which print it in the console's time zone.
            "read_at": datetime.fromisoformat(snapshot["as_of"]),
            **page_body,
        },
    )


@never_cache
@staff_member_required
@require_GET
def finance_overview(request):
    return _page(
        request,
        "admin/console/finance_overview.html",
        title="Finance",
        current="finance-dashboard",
        context={"list_links": _list_links(request.user)},
        operational_metrics=(*[key for key, *_ in HEADLINE], "refunds_failed"),
        include_rail_operations=True,
        include_payout_attention=True,
        build=lambda snapshot, params, scope, queries=None: build_overview(
            snapshot, params, scope, user=request.user
        ),
    )


@never_cache
@staff_member_required
@require_GET
def finance_payouts(request):
    requested = request.GET.get("cohort", "")
    return _page(
        request,
        "admin/console/finance_payouts.html",
        title="Payouts by Stripe",
        current="finance-payouts",
        refine=REFINE_HELD,
        operational_metrics=(),
        include_rail_operations=True,
        build=lambda snapshot, params, scope, queries=None: build_payouts(
            snapshot,
            params,
            scope,
            user=request.user,
            requested=requested,
            queries=queries,
        ),
    )


@never_cache
@staff_member_required
@require_GET
def finance_dzd(request):
    requested = request.GET.get("cohort", "")
    return _page(
        request,
        "admin/console/finance_dzd.html",
        title="Payouts by hand",
        current="finance-dzd",
        refine=REFINE_HELD,
        operational_metrics=(),
        include_rail_operations=True,
        build=lambda snapshot, params, scope, queries=None: build_dzd(
            snapshot,
            params,
            scope,
            user=request.user,
            requested=requested,
            queries=queries,
        ),
    )


@never_cache
@staff_member_required
@require_GET
def finance_exceptions(request):
    return _page(
        request,
        "admin/console/finance_exceptions.html",
        title="Stopped payouts",
        current="finance-exceptions",
        refine=REFINE_EXCEPTIONS,
        context={"period_filter": True},
        operational_metrics=(
            "refunds_failed",
            "refunds_requested",
            "refunds_processing",
            "refunds_finalized",
            "held_payouts",
            "user_disputed_payouts",
            "provider_disputed_payouts",
            "provider_disputes",
        ),
        include_rail_operations=True,
        build=lambda snapshot, params, scope, queries=None: {
            **build_exceptions(snapshot, params, scope, user=request.user),
            **_stopped(snapshot, queries, params, user=request.user),
        },
    )


@never_cache
@staff_member_required
@require_GET
def finance_reconciliation(request):
    return _page(
        request,
        "admin/console/finance_reconciliation.html",
        title="Accounting",
        current="finance-reconciliation",
        build=build_reconciliation,
    )
