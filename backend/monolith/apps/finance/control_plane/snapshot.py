"""Consistent read-only PostgreSQL snapshots for the Finance control plane."""

from contextlib import contextmanager
from dataclasses import asdict

from django.db import connection, transaction
from django.db.models import Count, Sum
from django.utils import timezone

from .definitions import VERSION, definitions
from .attention import snapshot_attention
from .queries import OWED_FIGURES, Queries
from .reconciliation import CHECKED_METRICS, reconcile

PROVIDERS = ("stripe", "chargily")


class FinanceSnapshotUnavailable(RuntimeError):
    """The strict reporting snapshot cannot be opened in this environment."""


@contextmanager
def consistent_read():
    if connection.vendor != "postgresql" or connection.in_atomic_block:
        raise FinanceSnapshotUnavailable(
            "Finance reporting requires a standalone PostgreSQL snapshot."
        )
    with transaction.atomic():
        with connection.cursor() as cursor:
            cursor.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY")
            cursor.execute("SET LOCAL statement_timeout = '10s'")
        yield


def _grouped(rows, keys, amount):
    """Payout facts added up by ``keys``; dinars only where every one of them is known."""
    groups = {}
    for row in rows:
        group = groups.setdefault(
            tuple(row[key] for key in keys),
            {
                **{key: row[key] for key in keys},
                "count": 0,
                "amount_eur_cents": 0,
                "amount_dzd": 0,
                "dzd_missing_count": 0,
            },
        )
        group["count"] += row["payouts"]
        group["amount_eur_cents"] += int(row[amount])
        group["amount_dzd"] += int(row["minor_total"] or 0)
        group["dzd_missing_count"] += row["payouts"] - row["minor_known"]
    for group in groups.values():
        if group["rail"] != "manual_dzd":
            del group["amount_dzd"], group["dzd_missing_count"]
        elif group["dzd_missing_count"]:
            group["amount_dzd"] = None
    return list(groups.values())


def payout_groups(queries):
    """Money still owed, by way of paying, state and funding source."""
    return _grouped(
        [row for row in queries.payout_facts if row["owed"]],
        ("rail", "bucket", "funding_mix"),
        "payable_total",
    )


def operational_groups(queries):
    """Orthogonal rail states, including settled rows and local commitment."""
    return _grouped(
        [row for row in queries.payout_facts if row["status"] != "cancelled"],
        ("rail", "operation_stage"),
        "amount_total",
    )


def _by_provider(rows, field):
    """One figure for each payment provider; one with no rows reads zero."""
    found = {
        row[field]: row
        for row in rows.values(field).annotate(
            count=Count("pk"), amount=Sum("amount_eur_cents")
        )
    }
    return {
        name: {
            "count": found[name]["count"] if name in found else 0,
            "amount_eur_cents": int(found[name]["amount"]) if name in found else 0,
            "status": "available",
        }
        for name in PROVIDERS
    }


def provider_split(queries):
    """Funding and refunds by their actual source provider, independent of how the
    traveler is paid. A mixed-source payout cohort is explicitly non-additive."""
    figures = {
        name: _by_provider(queries.figures[name].rows, field)
        for name, field in (
            ("gross_funded", "attempt__provider"),
            ("refunds_outstanding", "provider"),
            ("refunds_finalized", "provider"),
            ("source_reserved", "provider"),
        )
    }
    return {
        name: {
            **{key: split[name] for key, split in figures.items()},
            "balance": {
                "status": "unavailable",
                "amount": None,
                "retrieved_at": None,
            },
        }
        for name in PROVIDERS
    }


def snapshot_metadata(scope, *, as_of):
    """Shared scope metadata for both operational and reconciliation reads."""

    return {
        "definition_version": VERSION,
        "as_of": as_of.isoformat(),
        "scope": {
            key: value.isoformat() if hasattr(value, "isoformat") else value
            for key, value in asdict(scope).items()
        },
        "reporting_timezone": "Europe/Paris",
        "balance_basis": "current",
        "provider_filter_semantics": "Exact source for cash/refunds/reservations; any-source Deal cohort for revenue/liability. Mixed cohorts overlap and are not additive.",
    }


def build_snapshot(scope, *, metric_names=None):
    """The books in one consistent read.

    ``metric_names`` keeps it to the figures a page shows, and leaves the work
    queues out: the integrity checks and everything they need are always read.
    """
    with consistent_read():
        as_of = timezone.now()
        queries = Queries(scope, as_of=as_of)
        names = (
            (*queries.figures, *OWED_FIGURES)
            if metric_names is None
            else {*CHECKED_METRICS, *metric_names}
        )
        metrics = {name: queries.total(name) for name in names}
        queues = {}
        if metric_names is None:
            metrics["net_funded"] = {
                "count": None,
                "amount_eur_cents": metrics["gross_funded"]["amount_eur_cents"]
                - metrics["refunds_applied"]["amount_eur_cents"],
                "status": "available",
                "components": ["gross_funded", "refunds_applied"],
            }
            queues = {
                "rail_operations": operational_groups(queries),
                "payout_attention": snapshot_attention(queries.payouts),
            }
        return {
            **snapshot_metadata(scope, as_of=as_of),
            "metrics": metrics,
            "definitions": definitions(),
            "payouts": payout_groups(queries),
            **queues,
            "providers": provider_split(queries),
            "integrity": reconcile(queries, metrics),
            "provider_costs": {"status": "unavailable", "amount_eur_cents": None},
            "revenue_categories": {
                "status": "unavailable",
                "reason": "Existing ledger does not preserve category attribution of final settlement corrections.",
            },
            "limitations": [
                "No physical provider cash or available-to-spend assertion.",
                "Recognition is a read-only H0 earning-evidence projection; no new earned-revenue accounts or statutory/tax ledger.",
                "Failed refund executions are separate; current reservation semantics do not establish remaining entitlement.",
                "Legacy/unknown mode requires its own explicit query; no name-based QA exclusions.",
            ],
        }
