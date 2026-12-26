"""H5 drilldown rows, and the primitives every Finance surface shares.

H5.2 moved the Finance landing page, the queues, the exceptions and the
reconciliation detail into `finance_operations`. What stays here is the one
page this module still owns — the exact rows behind a single H5 metric — and
the scope, formatting and access primitives that page shares with them.

Everything on these two pages is a rendering of what
`apps.finance.control_plane` returned. This module chooses which of H5's values
to show, what to call them in an operator's words, and where a value can be
opened into the rows behind it. It does not add, subtract, convert, estimate or
re-derive a single amount — H5 stays the financial authority, and a total that
H5 does not publish does not appear here.

Three rules hold the boundary:

* **No arithmetic on money.** The only numeric work below is formatting integer
  cents and frozen minor units for display.
* **Null is not zero.** H5 deliberately returns `None`/`partial` where a value
  is unknown. That distinction survives into the page as *Not available* or
  *Partial*, never as `€0.00`.
* **Read-only.** Both views are GET-only and neither reaches any service that
  can move money. Acting on a payout stays on H3/H4's own audited screens,
  which the drilldown links to.
"""

from __future__ import annotations

from dataclasses import asdict
from datetime import datetime
from urllib.parse import urlencode

from django.conf import settings
from django.core.exceptions import PermissionDenied, ValidationError
from django.db import OperationalError
from django.http import Http404
from django.urls import reverse
from django.utils import timezone
from django.views.decorators.cache import never_cache
from django.views.decorators.http import require_GET

from apps.admin_panel import finance_dashboard_labels as words
from apps.core.admin_display import format_eur
from apps.core.templatetags.console import when
from apps.finance.control_plane.drilldown import drilldown
from apps.finance.control_plane.filters import Scope
from apps.finance.control_plane.snapshot import FinanceSnapshotUnavailable
from apps.finance.models import PaymentRefund, Payout

from .console_presenters import (
    build_table,
    datetime_cell,
    day_in_a_sentence,
    decimal_micros,
    format_minor_amount,
    lead_cell,
    money_cell,
    status_cell,
    text_cell,
)
from .permissions import (
    has_admin_permission,
    has_all_admin_permissions,
    staff_member_required,
)
from .utils import parse_positive_id

#: Every filter H5's `Scope` accepts for a page request. `metric`, `page` and
#: `page_size` belong to the drilldown and are added there.
SCOPE_FIELDS = (
    "mode",
    "period",
    "start",
    "end",
    "provider",
    "rail",
    "state",
    "held",
    "currency",
    "operation",
    "search",
)

_NUMERIC_FIELDS = frozenset({"amount_eur_cents", "connected", "transit", "settlement"})

_TIME_FIELDS = frozenset(
    {
        "attempt_succeeded_at",
        "succeeded_at",
        "settlement_at",
        "recognition_at",
        "effective_at",
        "transaction_created_at",
        "fx_snapshot_at",
    }
)

#: The order the technical details list a row's fields in; any other follows by name.
_FIELD_ORDER = (
    "payout_reference",
    "order_reference",
    "source_attempt_order_reference",
    "tracking_number",
    "traveler_reference",
    "amount_eur_cents",
    "settlement",
    "fx_rate_micros",
    "fx_snapshot_at",
    "connected",
    "transit",
    "status",
    "operation_stage",
    "bucket",
    "rail",
    "funding_mix",
    "provider",
    "purpose",
    "needs_attention",
    "attention_owner",
    "block_reason",
    "account",
    "transaction_kind",
    "transaction_created_at",
    "attempt_succeeded_at",
    "succeeded_at",
    "settlement_at",
    "recognition_at",
    "effective_at",
    "markers",
)

#: Stages that say more than the state word: where the money is, or who has the payout.
_STAGE_ADDS = (
    "claimed",
    "blocked",
    "failed_or_returned",
    "connected_balance_pending",
    "connected_funds",
    "bank_processing",
    "bank_in_transit",
    "transfer_committed_or_unknown",
)

#: What the "Figure" filter offers. A link may ask for any other H5 metric,
#: which is then listed under its own name.
_ROW_FIGURES = {
    key: words.FIGURES[key][0]
    for key in (
        "traveler_outstanding",
        "gross_funded",
        "recognized_revenue",
        "pending_earnings",
        "payouts_settled",
        "refunds_finalized",
        "payout_attention",
    )
}

_ENUM_FIELDS = {
    "bucket": words.LIABILITY_LABELS,
    "operation_stage": words.STAGE_LABELS,
    "rail": words.RAILS,
    "funding_mix": words.FUNDING_MIX,
    "account": words.LEDGER_ACCOUNTS,
    "transaction_kind": words.TRANSACTION_KINDS,
    "provider": words.PROVIDERS,
    "purpose": words.PURPOSES,
}


# ---------------------------------------------------------------------------
# Values
# ---------------------------------------------------------------------------


def _plural(count, metric):
    singular, plural = words.COUNT_NOUNS.get(metric, ("", ""))
    if count is None or not singular:
        return ""
    return f"{count:,} {singular if count == 1 else plural}"


def value(entry, metric=""):
    """One H5 `{count, amount_eur_cents, status}` result, ready to render.

    `amount_eur_cents is None` is H5 saying it does not know the total, which
    is a different statement from knowing it to be zero. Both survive.
    """

    entry = entry or {}
    amount = entry.get("amount_eur_cents")
    status = entry.get("status", "available")
    known = entry.get("known_amount_eur_cents")
    result = {
        "text": format_eur(amount) if amount is not None else "",
        "available": amount is not None,
        "partial": status == "partial",
        "count": entry.get("count"),
        "count_text": _plural(entry.get("count"), metric),
        "known_text": "",
        "dzd_text": "",
        "dzd_missing": entry.get("dzd_missing_count") or 0,
    }
    if amount is None:
        result["text"] = "Partial" if status == "partial" else "Not available"
    if known is not None:
        result["known_text"] = f"Known so far: {format_eur(known)}"
    if "amount_dzd" in entry:
        dzd_amount = entry.get("amount_dzd")
        result["dzd_text"] = (
            format_minor_amount(dzd_amount, 0, "DZD")
            if dzd_amount is not None
            else "Partial"
        )
    return result


# ---------------------------------------------------------------------------
# Scope
# ---------------------------------------------------------------------------


def default_mode():
    """Operational default follows explicit deployment intent, never a key swap."""
    from config.settings.payments import payment_mode

    return payment_mode(settings)


def scope_params(request, **overrides):
    """The request's H5 filters, with a mode and this page's own defaults."""

    # Unknown keys are deliberately left in place: `Scope.parse` refuses them
    # and the operator is told, rather than being shown a different question's
    # answer under the filters they thought they had set.
    params = request.GET.copy()
    if not params.get("mode"):
        params["mode"] = default_mode()
    if not params.get("period"):
        params["period"] = "30d"
    for key, replacement in overrides.items():
        params[key] = replacement
    return params


def _query(params, **overrides):
    values = {
        key: params.get(key, "")
        for key in (*SCOPE_FIELDS, "metric", "page", "page_size")
    }
    values.update(overrides)
    return urlencode({key: item for key, item in values.items() if item})


def _filter_state(params, scope):
    """The filter form's current selection, in words rather than in enums."""

    applied = []
    for key, labels in (
        ("provider", words.PROVIDERS),
        ("rail", words.RAILS),
        ("currency", {"EUR": "Settled in EUR", "DZD": "Settled in DZD"}),
        ("operation", words.STAGE_LABELS),
    ):
        selected = params.get(key, "")
        if selected:
            applied.append(labels.get(selected) or words.humanise(selected))
    if params.get("state"):
        applied.append(
            dict(Payout.Status.choices).get(params["state"])
            or words.humanise(params["state"])
        )
    if params.get("held"):
        applied.append(dict(words.HELD_CHOICES).get(params["held"], ""))
    if params.get("search"):
        applied.append(f"reference {params['search']}")
    return {
        "mode": params.get("mode", ""),
        "mode_label": words.MODES.get(params.get("mode", ""), "—"),
        "mode_help": words.MODE_HELP.get(params.get("mode", ""), ""),
        "period": params.get("period", "30d"),
        "start": params.get("start", ""),
        "end": params.get("end", ""),
        "provider": params.get("provider", ""),
        "rail": params.get("rail", ""),
        "state": params.get("state", ""),
        "held": params.get("held", ""),
        "currency": params.get("currency", ""),
        "operation": params.get("operation", ""),
        "search": params.get("search", ""),
        "applied": applied,
        "range_text": _range_text(scope),
        "mode_choices": tuple(words.MODES.items()),
        "period_choices": words.PERIODS,
        "provider_choices": (("", "All"), *words.PROVIDERS.items()),
        "rail_choices": (("", "All"), *words.RAILS.items()),
        "state_choices": (("", "All"), *Payout.Status.choices),
        "held_choices": words.HELD_CHOICES,
        "currency_choices": (("", "All"), ("EUR", "EUR"), ("DZD", "DZD")),
        "operation_choices": (("", "All"), *_operation_choices()),
    }


def _operation_choices():
    from apps.finance.control_plane.definitions import OPERATION_STAGES

    seen, rows = set(), []
    ordered = (*words.STRIPE_STAGE_ORDER, *words.MANUAL_STAGE_ORDER, *OPERATION_STAGES)
    for stage in ordered:
        if stage in seen or stage not in OPERATION_STAGES:
            continue
        seen.add(stage)
        rows.append((stage, words.STAGE_LABELS.get(stage) or words.humanise(stage)))
    return tuple(rows)


def _read_at(value):
    """A snapshot timestamp in the reporting timezone an operator works in."""

    from zoneinfo import ZoneInfo

    from apps.finance.control_plane.definitions import REPORTING_TIMEZONE

    try:
        moment = datetime.fromisoformat(value).astimezone(ZoneInfo(REPORTING_TIMEZONE))
    except (TypeError, ValueError):  # pragma: no cover - defensive
        return value
    return moment.strftime("%d %b %Y, %H:%M ") + REPORTING_TIMEZONE.split("/")[-1]


def _range_text(scope):
    if scope is None:
        return ""
    # `Scope` stores a half-open range; the last included day is the day before
    # its exclusive end, which is the day an operator actually selected.
    from datetime import timedelta

    first = scope.start.date()
    last = (scope.end - timedelta(days=1)).date()
    if first == last:
        return first.strftime("%d %b %Y")
    return f"{first.strftime('%d %b %Y')} – {last.strftime('%d %b %Y')}"


# ---------------------------------------------------------------------------
# Drilldown view model
# ---------------------------------------------------------------------------


def _settlement_cell(row):
    amount = row.get("payout_amount_minor")
    if amount is None:
        return "Not recorded"
    return format_minor_amount(
        amount, row.get("payout_amount_exponent") or 0, row.get("payout_currency") or ""
    )


def _rate_cell(row):
    micros = row.get("fx_rate_micros")
    if not micros:
        return "Not recorded"
    rate = decimal_micros(int(micros)).normalize()
    return f"1 EUR = {rate:,f} {row.get('payout_currency') or ''}".strip()


def _marker_cell(row):
    """Only the three facts that say something is holding this payout up.

    H5's `exposed` flag is deliberately not a marker. It is true of any award
    with an accepted instruction, including one that has already been paid, and
    every payout row already carries an `operation_stage` that says where the
    money actually is — paid, at the connected account, in bank transit. A
    marker reading "Externally committed" next to a stage reading "Paid" is two
    columns contradicting each other about the same row.
    """

    marks = []
    if row.get("has_hold"):
        marks.append("Hold")
    if row.get("has_user_dispute"):
        marks.append("Wassla dispute")
    if row.get("has_provider_dispute"):
        marks.append("Provider dispute")
    return marks


def _row_pk(row, kind):
    """The primary key behind an H5 drilldown row reference.

    H5 stamps every row with `<KIND>-<primary key>` precisely because the
    legacy finance tables carry no UUID of their own. For a payout row that key
    is the Payout id, which is what the H3/H4 operational screen is addressed
    by, so the link needs no extra query and exposes nothing new.
    """

    prefix, _, identifier = str(row.get("row_reference") or "").partition("-")
    if prefix != kind:
        return None
    return parse_positive_id(identifier)


def _format_field(field, raw):
    if field in _NUMERIC_FIELDS:
        return format_eur(raw) if raw is not None else "Not available"
    if field in _TIME_FIELDS:
        # The template's `when` shows it in the console's time zone.
        return datetime.fromisoformat(str(raw)) if raw else "—"
    if field in _ENUM_FIELDS:
        return _ENUM_FIELDS[field].get(raw) or words.humanise(raw)
    if field == "status":
        return dict(Payout.Status.choices).get(raw) or words.humanise(raw)
    if isinstance(raw, bool):
        return "Yes" if raw else "No"
    if raw in (None, ""):
        return "—"
    return str(raw)


def _field_label(field):
    return words.FIELD_LABELS.get(field) or words.humanise(field).replace(" eur cents", "")


def _moment(raw):
    return datetime.fromisoformat(str(raw)) if raw else None


def _technical(raw, *, with_bucket):
    """Every stored fact of one row as ``(label, text)``; an absent one is left out."""

    row = dict(raw)
    del row["row_reference"]  # it is the line's heading
    if not with_bucket:
        row.pop("bucket", None)
    derived = {
        key: row.pop(key, None)
        for key in (
            "payout_amount_minor",
            "payout_amount_exponent",
            "payout_currency",
            "amount_minor",
            "currency",
            "has_hold",
            "has_user_dispute",
            "has_provider_dispute",
            "exposed",
        )
    }
    words_of = {}
    if derived["payout_currency"] or derived["payout_amount_minor"] is not None:
        words_of["settlement"] = _settlement_cell(derived)
    if derived["amount_minor"] is not None and derived["currency"]:
        words_of["provider_dispute_amount"] = _provider_dispute_amount(derived)
    if "fx_rate_micros" in row:
        words_of["fx_rate_micros"] = _rate_cell({**derived, **raw})
    if any(key in raw for key in ("has_hold", "has_user_dispute")):
        words_of["markers"] = ", ".join(_marker_cell(derived)) or "None"
    row.update(words_of)
    facts = []
    for field in sorted(
        row,
        key=lambda name: (
            _FIELD_ORDER.index(name) if name in _FIELD_ORDER else len(_FIELD_ORDER),
            name,
        ),
    ):
        text = words_of[field] if field in words_of else _format_field(field, row[field])
        if isinstance(text, datetime):
            text = when(text)
        if text != "—":
            facts.append((_field_label(field), text))
    return facts


def _money(cents, secondary=""):
    if cents is None:
        return text_cell("Not available", secondary, kind="money")
    return money_cell(cents, secondary)


def _payout_table(rows, *, user):
    """Payout rows as the drawing has them, in the payout register's own state words."""

    from .console_views import _payout_how, _payout_state, _with_holds

    # One query for the whole page: the state words need the payout itself.
    payouts = {
        payout.pk: payout
        for payout in _with_holds(
            Payout.objects.filter(pk__in=[_row_pk(raw, "PAYOUT") for raw in rows])
            .select_related("traveler", "deal")
        )
    }
    may_open = has_admin_permission(user, "view_payouts")
    built = []
    for raw in rows:
        pk = _row_pk(raw, "PAYOUT")
        payout = payouts[pk]
        # The state as the figure's own read saw it.
        payout.status = raw["status"]
        state = _payout_state(payout, holds=payout.payout_holds + payout.deal_holds)

        # A second line says only what the state word does not.
        notes = []
        said, stage = state["primary"], raw["operation_stage"]
        if stage in _STAGE_ADDS and not words.STAGE_LABELS[stage].startswith(said):
            notes.append(words.STAGE_LABELS[stage])
        reason = raw.get("block_reason")
        repeated = {
            "dispute_active": raw["has_user_dispute"] or said == "Frozen by a dispute",
            "payout_on_hold": raw["has_hold"]
            or stage == "blocked"
            or payout.status in ("blocked", "frozen"),
            "payout_failed": said == "Failed",
            "connected_balance_pending": stage == "connected_balance_pending",
        }.get(reason, False)
        if reason and not repeated:
            notes.append(words.ATTENTION_REASONS.get(reason) or words.humanise(reason))
        if owner := words.ATTENTION_OWNERS.get(raw.get("attention_owner")):
            notes.append(owner)

        marks = _marker_cell(raw)
        marks += [
            f"{format_eur(raw[key])} {place}"
            for key, place in (("connected", "at the Stripe account"), ("transit", "in bank transit"))
            if raw.get(key)
        ]
        if raw.get("bucket") == "inconsistent":
            marks.append("Inconsistent, needs review")

        # The frozen amount under the euros only where it says something else.
        amount, minor, currency = (
            raw["amount_eur_cents"], raw["payout_amount_minor"], raw["payout_currency"]
        )
        sent = ""
        if minor is not None and currency and currency != "EUR":
            sent = format_minor_amount(minor, raw.get("payout_amount_exponent") or 0, currency)
        elif minor is not None and currency == "EUR" and minor != amount:
            sent = f"{format_eur(minor)} frozen to send"
        rate = ""
        if raw.get("fx_rate_micros"):
            rate = _rate_cell(raw)
            if frozen := _moment(raw.get("fx_snapshot_at")):
                rate += f", set {day_in_a_sentence(frozen)} {timezone.localtime(frozen):%H:%M}"

        reference = str(raw["payout_reference"])[:8]
        number = raw.get("tracking_number") or ""
        built.append(
            {
                "cells": (
                    {
                        **lead_cell(
                            reference,
                            number,
                            href=reverse("admin_console:payout-detail", args=[pk]) if may_open else "",
                            aria_label=f"{reference}, open the payout of {number or 'this traveler'}",
                        ),
                        "nowrap": True,
                    },
                    {
                        **text_cell(
                            (may_open and payout.traveler.full_name) or raw["traveler_reference"]
                        ),
                        "member": True,
                    },
                    {**_money(amount, sent), "nowrap": True},
                    {**text_cell(_payout_how(payout), rate), "nowrap": True},
                    {**state, "secondary": " · ".join(notes)},
                    {**text_cell(words.FUNDING_MIX.get(raw["funding_mix"], "Not known")), "css": "x"},
                    # An empty mark is not worth a line on a phone.
                    {**text_cell(", ".join(marks) or "None"), "css": "" if marks else "x"},
                )
            }
        )
    columns = (
        "Payout", "Traveler", "Amount", "How it is paid", "State", "Sender paid by", "Marks"
    )
    return columns, built


def _ledger_table(rows, *, user):
    built = []
    for raw in rows:
        reference = next(
            (
                f"{name} {str(raw[key])[:8]}"
                for key, name in (("payout_reference", "Payout"), ("order_reference", "Order"))
                if raw.get(key)
            ),
            "",
        )
        dated = next(
            (
                raw[key]
                for key in (
                    "effective_at",
                    "settlement_at",
                    "attempt_succeeded_at",
                    "transaction_created_at",
                )
                if raw.get(key)
            ),
            None,
        )
        built.append(
            {
                "cells": (
                    text_cell(raw.get("tracking_number") or "No parcel", reference, kind="lead"),
                    _money(raw["amount_eur_cents"]),
                    text_cell(_format_field("account", raw.get("account"))),
                    text_cell(_format_field("transaction_kind", raw.get("transaction_kind"))),
                    datetime_cell(_moment(dated)),
                )
            }
        )
    return ("Delivery", "Amount", "Account", "Entry", "Dated"), built


def _refund_table(rows, *, user):
    from .console_views import REFUND_WORDS

    may_open = any(
        has_admin_permission(user, code)
        for code in ("issue_refunds", "settle_manual_refunds")
    )
    built = []
    for raw in rows:
        pk = _row_pk(raw, "REFUND")
        order = f"Order {str(raw.get('order_reference') or '')[:8]}"
        number = raw.get("tracking_number") or ""
        built.append(
            {
                "cells": (
                    lead_cell(
                        number or order,
                        order if number else "",
                        href=reverse("admin_console:refund-detail", args=[pk]) if may_open else "",
                        aria_label=f"{number or order}, open the refund",
                    ),
                    _money(raw["amount_eur_cents"]),
                    status_cell(
                        raw["status"],
                        REFUND_WORDS.get(raw["status"])
                        or PaymentRefund.Status(raw["status"]).label,
                    ),
                    text_cell(words.provider_word(raw["provider"])),
                    datetime_cell(_moment(raw.get("succeeded_at"))),
                )
            }
        )
    return ("Refund", "Amount", "State", "Sent back through", "Returned"), built


def _allocation_table(rows, *, user):
    built = [
        {
            "cells": (
                text_cell(str(raw.get("payout_reference") or "")[:8], kind="lead"),
                _money(raw["amount_eur_cents"]),
                text_cell(words.provider_word(raw.get("provider"))),
                text_cell(_format_field("purpose", raw.get("purpose"))),
                text_cell(str(raw.get("source_attempt_order_reference") or "")[:8]),
            )
        }
        for raw in rows
    ]
    return ("Payout", "Amount", "Paid through", "For", "Source order"), built


def _provider_dispute_amount(raw) -> str:
    minor = raw.get("amount_minor")
    currency = str(raw.get("currency") or "").upper()
    if minor is None or not currency:
        return ""
    return format_minor_amount(minor, 2, currency)


def _provider_dispute_table(rows, *, user):
    built = [
        {
            "cells": (
                text_cell(str(raw.get("source_attempt_order_reference") or "")[:8], kind="lead"),
                _money(raw["amount_eur_cents"], _provider_dispute_amount(raw)),
                text_cell(words.provider_word(raw.get("provider"))),
                status_cell(raw["status"], words.humanise(raw["status"])),
            )
        }
        for raw in rows
    ]
    return ("Order", "Amount", "Provider", "State"), built


#: By the kind H5 stamps on every row reference (`<KIND>-<key>`).
_TABLES = {
    "PAYOUT": _payout_table,
    "LEDGER": _ledger_table,
    "REFUND": _refund_table,
    "ALLOCATION": _allocation_table,
    "PROVIDER_DISPUTE": _provider_dispute_table,
}


def build_rows(result, params, *, user):
    """H5's drilldown rows as a short table, and every stored fact of them beside it."""

    rows = result["rows"]
    # The exclusive liability bucket classifies *outstanding* payable. The
    # operational cohort deliberately includes settled awards, whose payable is
    # zero, so their bucket is not a statement about liability at all — and
    # "Processing or externally committed" beside a stage of "Paid" reads as a
    # contradiction. The stage is the authoritative fact there.
    with_bucket = result["metric"] not in ("payout_operations", "payout_attention")
    table = None
    if rows:
        columns, built = _TABLES[rows[0]["row_reference"].rpartition("-")[0]](rows, user=user)
        table = build_table(columns, built)
    page = result["page"]
    return {
        "table": table,
        "technical": [
            {"reference": raw["row_reference"], "facts": _technical(raw, with_bucket=with_bucket)}
            for raw in rows
        ],
        "page": page,
        "page_size": result["page_size"],
        "has_next": result["has_next"],
        "has_previous": page > 1,
        "previous_url": _rows_url(params, page - 1) if page > 1 else "",
        "next_url": _rows_url(params, page + 1) if result["has_next"] else "",
        "totals": value(result["totals"], result["metric"]),
        "read_at": _moment(result["as_of"]),
        "version": result["definition_version"],
    }


def _rows_url(params, page):
    return f"{reverse('admin_console:finance-rows')}?{_query(params, page=str(page))}"


# ---------------------------------------------------------------------------
# Views
# ---------------------------------------------------------------------------


def _guard(request):
    """Finance and Super only, and only while the flag is on.

    The capability check runs first so a role that may not see Finance data
    learns nothing from the flag's state, and the flag answers 404 rather than
    403 so a disabled dashboard is indistinguishable from a route that was
    never built.
    """

    if not has_all_admin_permissions(request.user, "view_finance_summary"):
        raise PermissionDenied("Finance summary access is required.")
    if not settings.FINANCE_DASHBOARD_ENABLED:
        raise Http404


def _render(request, template, context, *, status=200):
    from .console_views import _render as render_console

    return render_console(request, template, context, status=status)


def _page_context(request, params, scope=None):
    return {
        "title": "Accounting",
        "filters": _filter_state(params, scope),
        "rows_url": reverse("admin_console:finance-rows"),
        "reset_url": reverse("admin_console:finance-dashboard"),
    }


@never_cache
@staff_member_required
@require_GET
def finance_rows(request):
    """The exact rows behind one H5 metric, bounded and paged by H5."""

    _guard(request)
    params = scope_params(request)
    # The "Line by line" tab names no figure: it opens on what is owed.
    metric = params["metric"] = params.get("metric") or "traveler_outstanding"
    dashboard = reverse("admin_console:finance-dashboard")
    back_url = f"{dashboard}?{_query(params, metric='', page='')}"
    context = {
        **_page_context(request, params),
        "metric": metric,
        "metric_label": "",
        "figures": _ROW_FIGURES.items(),
        "back_url": back_url,
    }
    try:
        scope = Scope.parse(params)
        result = drilldown(
            scope,
            metric=metric,
            page=params.get("page") or 1,
            page_size=params.get("page_size") or 50,
        )
    except ValidationError as exc:
        return _render(
            request,
            "admin/console/finance_rows.html",
            {**context, "errors": list(exc.messages)},
            status=400,
        )
    except (OperationalError, FinanceSnapshotUnavailable):
        return _render(
            request,
            "admin/console/finance_rows.html",
            {**context, "unavailable": True},
            status=503,
        )
    from apps.finance.control_plane.definitions import DEFINITIONS

    definition = DEFINITIONS.get(metric)
    label, counts, leaves_out, dated_by = words.figure_words(
        metric, asdict(definition) if definition else None
    )
    context.update(
        _page_context(request, params, scope),
        metric=metric,
        metric_label=label,
        figures={**_ROW_FIGURES, metric: label}.items(),
        metric_definition=counts,
        metric_time_basis=dated_by,
        metric_exclusion=leaves_out,
        back_url=back_url,
        **build_rows(result, params, user=request.user),
    )
    return _render(request, "admin/console/finance_rows.html", context)
