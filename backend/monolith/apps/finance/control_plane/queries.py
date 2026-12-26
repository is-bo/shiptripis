"""One contributing-row query per KPI, reused for totals and drilldowns.

Existence/subqueries preserve one row per economic fact across multiple holds,
funding sources and bank allocations. No service that mutates money is imported.
"""

from dataclasses import dataclass
from functools import cached_property

from django.db import connection
from django.db.models import (
    BigIntegerField,
    Case,
    CharField,
    Count,
    Exists,
    F,
    OuterRef,
    Q,
    Subquery,
    Sum,
    Value,
    When,
)
from django.db.models.functions import Cast, Coalesce, Concat, Greatest, Least

from apps.deals.models import DealEvent
from apps.disputes.models import Dispute
from apps.finance.models import (
    FinanceHold,
    LedgerEntry,
    PaymentAttempt,
    PaymentOrder,
    PaymentProviderEvent,
    PaymentRefund,
    Payout,
    PayoutAttempt,
    PayoutEvent,
    PayoutFundingAllocation,
    ProviderDispute,
    StripeDisbursementAllocation,
)

from .definitions import LIABILITY_BUCKETS

ACTIVE_DISPUTES = ("open", "awaiting_evidence", "under_review")
ACTIVE_PROVIDER_DISPUTES = (
    "warning_needs_response",
    "warning_under_review",
    "needs_response",
    "under_review",
    "lost",
)
COMMITTED = ("dispatch_committed", "unknown", "accepted", "sent", "succeeded")

#: The figures over money still owed: which of the unpaid payouts each one counts.
OWED_FIGURES = {
    "traveler_outstanding": {},
    "externally_committed": {"exposed": True},
    "user_disputed_payouts": {"has_user_dispute": True},
    "held_payouts": {"has_hold": True},
    "provider_disputed_payouts": {"has_provider_dispute": True},
    **{f"liability_{bucket}": {"bucket": bucket} for bucket in LIABILITY_BUCKETS},
}

#: What tells one payout from another in any figure.
PAYOUT_FACTS = (
    "rail",
    "bucket",
    "funding_mix",
    "operation_stage",
    "status",
    "exposed",
    "has_hold",
    "has_user_dispute",
    "has_provider_dispute",
)


def mode_ledger(mode):
    """Resolve a narrow existing legacy metadata gap using explicit row evidence.

    record_refund historically inferred transaction mode from *applied* order
    captures, so refunding an entirely unapplied capture can leave the ledger
    mode unknown. The refund and its capture still carry agreeing explicit
    modes. Attribute those rows in SQL and disclose the fallback in integrity;
    never infer from names, current credentials or a different known mode.
    """
    # H1 migration 0012 classified old attempts, but deliberately did not
    # rewrite immutable ledger transactions introduced with unknown mode.
    # Re-prove that evidence rather than trusting a mode label or credentials.
    events = PaymentProviderEvent.objects.filter(
        attempt_id=OuterRef("attempt_id"),
        order_id=OuterRef("order_id"),
        provider=OuterRef("attempt__provider"),
        signature_verified=True,
    )
    evidence = events.filter(processing_result="applied").filter(
        Q(payload__livemode=False, attempt__provider_mode="test")
        | Q(payload__livemode=True, attempt__provider_mode="live")
    )
    conflicts = events.filter(
        Q(payload__livemode=True, attempt__provider_mode="test")
        | Q(payload__livemode=False, attempt__provider_mode="live")
        | Q(payload__data__object__livemode=True, attempt__provider_mode="test")
        | Q(payload__data__object__livemode=False, attempt__provider_mode="live")
        | Q(provider_mode="live", attempt__provider_mode="test")
        | Q(provider_mode="test", attempt__provider_mode="live")
    )
    other_links = LedgerEntry.objects.filter(
        transaction_id=OuterRef("transaction_id")
    ).exclude(attempt_id=OuterRef("attempt_id"), order_id=OuterRef("order_id"))
    rows = LedgerEntry.objects.annotate(
        proven_capture=Exists(evidence),
        conflicting_capture=Exists(conflicts),
        ambiguous_capture=Exists(other_links),
    ).annotate(
        mode_provenance=Case(
            When(
                transaction__provider_mode="legacy_unknown",
                transaction__kind="customer_payment",
                attempt__provider_mode__in=("test", "live"),
                attempt__mode_evidence="historical_provider_evidence",
                attempt__status="succeeded",
                attempt__order_id=F("order_id"),
                proven_capture=True,
                conflicting_capture=False,
                ambiguous_capture=False,
                then=Value("derived_from_authoritative_payment_attempt"),
            ),
            default=Value("stored"),
            output_field=CharField(),
        )
    )
    return rows.annotate(
        accounting_mode=Case(
            When(
                mode_provenance="derived_from_authoritative_payment_attempt",
                then=F("attempt__provider_mode"),
            ),
            When(
                transaction__provider_mode="legacy_unknown",
                refund__provider_mode__in=("test", "live"),
                refund__attempt__provider_mode=F("refund__provider_mode"),
                then=F("refund__provider_mode"),
            ),
            default=F("transaction__provider_mode"),
            output_field=CharField(),
        )
    ).filter(accounting_mode=mode)


def sum_subquery(queryset, group, field="amount_eur_cents"):
    return Coalesce(
        Subquery(
            queryset.order_by()
            .values(group)
            .annotate(total=Sum(field))
            .values("total")[:1],
            output_field=BigIntegerField(),
        ),
        Value(0),
        output_field=BigIntegerField(),
    )


def exclude_manual_cancellations(rows):
    """Drop payout legs proven reversed by a manual cancellation or bank return.

    Only the exact pair written by `payout_manual._reverse_paid_settlement`
    qualifies: the original `manual_transfer_settled` event, a linked
    correction in the same provider mode carrying the opposite traveler
    payable leg on that same manual payout, and its cancellation or
    evidenced bank-return event.
    """
    cancellation = PayoutEvent.objects.filter(
        Q(reason_code="manual_transfer_cancelled")
        | Q(reason_code="manual_transfer_returned", evidence__isnull=False),
        payout_id=OuterRef("payout_id"),
        payout__method="manual",
        payout__provider_mode=OuterRef("transaction__provider_mode"),
        previous_state="paid",
        new_state="failed",
        ledger_transaction__reverses_id=OuterRef("transaction_id"),
        ledger_transaction__kind="correction",
        ledger_transaction__provider_mode=OuterRef("transaction__provider_mode"),
        ledger_transaction__entries__payout_id=OuterRef("payout_id"),
        ledger_transaction__entries__account="traveler_payable",
        ledger_transaction__entries__amount_eur_cents=-OuterRef("amount_eur_cents"),
    )
    settlement = PayoutEvent.objects.filter(
        payout_id=OuterRef("payout_id"),
        payout__method="manual",
        payout__provider_mode=OuterRef("transaction__provider_mode"),
        reason_code="manual_transfer_settled",
        previous_state="sent",
        new_state="paid",
        ledger_transaction_id=OuterRef("transaction_id"),
    )
    return rows.exclude(
        Exists(cancellation),
        Exists(settlement),
        transaction__kind="payout",
        account="traveler_payable",
        amount_eur_cents__gt=0,
    )


def source_deal(prefix=""):
    """Deposits keep their original order; credited_into supplies Deal lineage."""
    return Coalesce(
        F(prefix + "order__deal_id"), F(prefix + "order__credited_into__deal_id")
    )


@dataclass(frozen=True)
class MetricQuery:
    rows: object
    amount: str = "amount_eur_cents"
    sign: int = 1
    kind: str = "ledger"
    dzd: str = ""

    def aggregate(self):
        fields = {
            "count": Count("pk"),
            "amount": Sum(self.amount),
            "known": Count(self.amount),
        }
        if self.dzd:
            fields.update(dzd=Sum(self.dzd), dzd_known=Count(self.dzd))
        value = self.rows.aggregate(**fields)
        complete = value["known"] == value["count"]
        result = {
            "count": value["count"],
            "amount_eur_cents": int(value["amount"] or 0) * self.sign
            if complete
            else None,
            "status": "available" if complete else "partial",
        }
        if not complete:
            result["known_amount_eur_cents"] = int(value["amount"] or 0) * self.sign
        if self.dzd:
            result["amount_dzd"] = (
                int(value["dzd"] or 0) if value["dzd_known"] == value["count"] else None
            )
            result["dzd_missing_count"] = value["count"] - value["dzd_known"]
        return result


class Queries:
    def __init__(self, scope, *, as_of):
        self.scope, self.as_of = scope, as_of
        self.payouts = self._payouts()
        self.has_cohort = bool(
            scope.rail
            or scope.state
            or scope.held
            or scope.search
            or scope.currency
            or scope.operation
        )

    def _payouts(self):
        mode, scope = self.scope.mode, self.scope
        ledger = mode_ledger(mode).filter(deal_id=OuterRef("deal_id"))
        holds = FinanceHold.objects.filter(cleared_at__isnull=True).filter(
            Q(payout_id=OuterRef("pk"))
            | Q(deal_id=OuterRef("deal_id"))
            | Q(account_id=OuterRef("stripe_account_id"), account_id__isnull=False)
            | Q(
                account_id=OuterRef("active_instruction_version__stripe_account_id"),
                account_id__isnull=False,
            )
            | Q(
                source_attempt_id=OuterRef("funding_attempt_id"),
                source_attempt_id__isnull=False,
            )
            | Q(
                source_attempt__payout_allocations__payout_id=OuterRef("pk"),
                source_attempt__payout_allocations__provider_mode=mode,
            )
        )
        sources = PaymentAttempt.objects.filter(
            provider_mode=mode, status="succeeded", is_unapplied=False
        ).filter(
            Q(order__deal_id=OuterRef("deal_id"))
            | Q(order__credited_into__deal_id=OuterRef("deal_id"))
        )
        provider_disputes = ProviderDispute.objects.filter(
            provider_mode=mode, status__in=ACTIVE_PROVIDER_DISPUTES
        ).filter(
            Q(source_attempt__order__deal_id=OuterRef("deal_id"))
            | Q(source_attempt__order__credited_into__deal_id=OuterRef("deal_id"))
        )
        rows = (
            Payout.objects.filter(provider_mode=mode)
            .annotate(
                payable=-sum_subquery(
                    ledger.filter(account="traveler_payable"), "deal_id"
                ),
                connected=sum_subquery(
                    ledger.filter(account="connect_funds"), "deal_id"
                ),
                transit=sum_subquery(
                    ledger.filter(account="payout_in_transit"), "deal_id"
                ),
                has_hold=Exists(holds),
                has_user_dispute=Exists(
                    Dispute.objects.filter(
                        deal_id=OuterRef("deal_id"), status__in=ACTIVE_DISPUTES
                    )
                ),
                has_provider_dispute=Exists(provider_disputes),
                has_dispute_hold=Exists(
                    holds.filter(kind__in=("dispute", "provider_dispute"))
                ),
                has_commitment=Exists(
                    PayoutAttempt.objects.filter(
                        payout_id=OuterRef("pk"),
                        provider_mode=mode,
                        status__in=COMMITTED,
                    )
                ),
                has_prepared=Exists(
                    PayoutAttempt.objects.filter(
                        payout_id=OuterRef("pk"), provider_mode=mode, status="prepared"
                    )
                ),
                stripe_source=Exists(sources.filter(provider="stripe")),
                chargily_source=Exists(sources.filter(provider="chargily")),
            )
            .annotate(
                is_disputed=Case(
                    When(
                        Q(has_user_dispute=True)
                        | Q(has_provider_dispute=True)
                        | Q(has_dispute_hold=True)
                        | Q(status="frozen"),
                        then=True,
                    ),
                    default=False,
                ),
                exposed=Case(
                    When(
                        Q(has_commitment=True) | ~Q(connected=0) | ~Q(transit=0),
                        then=True,
                    ),
                    default=False,
                ),
                rail=Case(
                    When(
                        method="stripe_transfer",
                        payout_currency="EUR",
                        then=Value("stripe_eur"),
                    ),
                    When(
                        method="manual", payout_currency="DZD", then=Value("manual_dzd")
                    ),
                    When(
                        method="manual", payout_currency="EUR", then=Value("manual_eur")
                    ),
                    default=Value("legacy_unclassified"),
                    output_field=CharField(),
                ),
                funding_mix=Case(
                    When(stripe_source=True, chargily_source=True, then=Value("mixed")),
                    When(stripe_source=True, then=Value("stripe")),
                    When(chargily_source=True, then=Value("chargily")),
                    default=Value("unclassified"),
                    output_field=CharField(),
                ),
            )
            .annotate(
                bucket=Case(
                    When(
                        Q(payable__lt=0)
                        | (Q(status__in=("paid", "cancelled")) & ~Q(payable=0)),
                        then=Value("inconsistent"),
                    ),
                    When(is_disputed=True, then=Value("disputed")),
                    When(has_hold=True, then=Value("held")),
                    When(
                        Q(status__in=("blocked", "failed"))
                        | (
                            ~Q(block_reason="")
                            & ~Q(block_reason="connected_balance_pending")
                        ),
                        then=Value("blocked"),
                    ),
                    When(status="sent", then=Value("sent")),
                    When(
                        Q(exposed=True) | Q(status="processing"),
                        then=Value("processing"),
                    ),
                    When(
                        deal__delivery_confirmed_at__isnull=False,
                        deal__protection_ends_at__gt=self.as_of,
                        then=Value("protection"),
                    ),
                    When(
                        deal__delivery_confirmed_at__isnull=True,
                        eligibility_basis__in=("", "delivery_protection"),
                        then=Value("pre_delivery"),
                    ),
                    When(
                        status="scheduled",
                        eligible_at__isnull=False,
                        then=Value("scheduled"),
                    ),
                    When(
                        status="eligible",
                        eligible_at__isnull=False,
                        then=Value("eligible"),
                    ),
                    default=Value("awaiting_release"),
                    output_field=CharField(),
                )
            )
        )
        bank = (
            StripeDisbursementAllocation.objects.filter(
                payout_id=OuterRef("pk"),
                disbursement__provider_mode=mode,
            )
            .order_by("-disbursement__created_at", "-pk")
            .values("disbursement__status")[:1]
        )
        rows = rows.annotate(bank_stage=Subquery(bank)).annotate(
            operation_stage=Case(
                When(status="paid", then=Value("settled")),
                When(is_disputed=True, then=Value("disputed")),
                When(has_hold=True, then=Value("held")),
                When(
                    bank_stage__in=("failed", "canceled", "returned"),
                    then=Value("failed_or_returned"),
                ),
                When(status__in=("blocked", "failed"), then=Value("blocked_or_failed")),
                When(
                    rail__in=("manual_dzd", "manual_eur"),
                    status="sent",
                    then=Value("transfer_sent"),
                ),
                When(
                    rail__in=("manual_dzd", "manual_eur"),
                    status="processing",
                    then=Value("transfer_processing"),
                ),
                When(
                    rail__in=("manual_dzd", "manual_eur"),
                    has_prepared=True,
                    then=Value("claimed"),
                ),
                When(
                    rail__in=("manual_dzd", "manual_eur"),
                    status__in=("eligible", "scheduled"),
                    then=Value("waiting_for_finance"),
                ),
                When(bank_stage="in_transit", then=Value("bank_in_transit")),
                When(
                    bank_stage__in=("committed", "unknown", "pending"),
                    then=Value("bank_processing"),
                ),
                When(
                    connected__gt=0,
                    block_reason="connected_balance_pending",
                    then=Value("connected_balance_pending"),
                ),
                When(connected__gt=0, then=Value("connected_funds")),
                When(exposed=True, then=Value("transfer_committed_or_unknown")),
                default=F("bucket"),
                output_field=CharField(),
            )
        )
        if scope.operation:
            rows = rows.filter(operation_stage=scope.operation)
        if scope.provider:
            rows = rows.filter(**{scope.provider + "_source": True})
        if scope.rail:
            rows = rows.filter(
                rail__in=("manual_dzd", "manual_eur")
                if scope.rail == "manual"
                else (scope.rail,)
            )
        if scope.currency:
            rows = rows.filter(payout_currency=scope.currency)
        if scope.state:
            rows = rows.filter(status=scope.state)
        if scope.held:
            condition = Q(has_hold=True) | Q(is_disputed=True)
            rows = (
                rows.filter(is_disputed=True)
                if scope.held == "disputed"
                else rows.filter(condition if scope.held == "true" else ~condition)
            )
        if scope.search:
            if scope.search_kind == "tracking_number":
                rows = rows.filter(deal__delivery_request__tracking_number=scope.search)
            elif scope.search_kind == "traveler":
                rows = rows.filter(traveler_id=int(scope.search[3:]))
            else:
                order_deals = (
                    PaymentOrder.objects.filter(public_reference=scope.search)
                    .annotate(linked_deal=Coalesce("deal_id", "credited_into__deal_id"))
                    .values("linked_deal")
                )
                rows = rows.filter(
                    Q(public_reference=scope.search) | Q(deal_id__in=order_deals)
                )
        return rows.order_by()

    @property
    def plain_payouts(self):
        """The payouts of the scope for a read that needs none of their facts: with no
        filter in force they are simply every payout of the mode."""
        if self.has_cohort or self.scope.provider:
            return self.payouts
        return Payout.objects.filter(provider_mode=self.scope.mode)

    @cached_property
    def payout_facts(self):
        """Every payout of the scope, counted and added up by the facts the figures ask for.

        The payout projection is the costly read here, so it runs once. It is grouped
        from outside: grouped by the ORM, each rule would be written into the SQL twice.
        """
        rows, params = self.payouts.values(
            *PAYOUT_FACTS, "payable", "amount_eur_cents", "payout_amount_minor"
        ).query.sql_with_params()
        keys = ", ".join(PAYOUT_FACTS)
        with connection.cursor() as cursor:
            cursor.execute(
                f"""
                SELECT {keys}, owed,
                       COUNT(*) AS payouts,
                       SUM(payable) AS payable_total,
                       SUM(amount_eur_cents) AS amount_total,
                       SUM(expected) AS expected_total,
                       COUNT(*) FILTER (WHERE payable <> expected) AS mismatches,
                       SUM(payout_amount_minor) AS minor_total,
                       COUNT(payout_amount_minor) AS minor_known
                FROM (
                    SELECT *, payable <> 0 AS owed,
                           CASE WHEN status IN ('paid', 'cancelled') THEN 0
                                ELSE amount_eur_cents END AS expected
                    FROM ({rows}) AS payout
                ) AS fact
                GROUP BY {keys}, owed
                """,
                params,
            )
            names = [column.name for column in cursor.description]
            return [dict(zip(names, row)) for row in cursor.fetchall()]

    def metric(self, name):
        """The rows behind one figure, or nothing for a figure there is not."""
        if name in OWED_FIGURES:
            rows = self.payouts.exclude(payable=0).filter(**OWED_FIGURES[name])
            return MetricQuery(rows, "payable", kind="payout")
        return self.figures.get(name)

    def total(self, name):
        """A figure's count and amount. One over money still owed comes from
        ``payout_facts``, so sixteen of them cost one read."""
        if name not in OWED_FIGURES:
            return self.figures[name].aggregate()
        wanted = {"owed": True, **OWED_FIGURES[name]}
        rows = [
            row
            for row in self.payout_facts
            if all(row[key] == value for key, value in wanted.items())
        ]
        return {
            "count": sum(row["payouts"] for row in rows),
            "amount_eur_cents": int(sum(row["payable_total"] for row in rows)),
            "status": "available",
        }

    @cached_property
    def ledger_facts(self):
        """The ledger of the scope by account and by how each line got its mode."""
        return list(
            self.ledger()
            .annotate(
                derived=Case(
                    When(
                        mode_provenance="derived_from_authoritative_payment_attempt",
                        then=True,
                    ),
                    default=False,
                ),
                attributed=Case(
                    When(transaction__provider_mode=self.scope.mode, then=False),
                    default=True,
                ),
            )
            .values("account", "derived", "attributed")
            .annotate(entries=Count("pk"), total=Sum("amount_eur_cents"))
        )

    def captures(self, *, applied=True):
        rows = PaymentAttempt.objects.filter(
            provider_mode=self.scope.mode, status="succeeded"
        )
        if applied:
            rows = rows.filter(is_unapplied=False)
        if self.scope.provider:
            rows = rows.filter(provider=self.scope.provider)
        if self.has_cohort:
            rows = rows.annotate(linked_deal=source_deal())
            cohort = Q(linked_deal__in=self.payouts.values("deal_id"))
            # An unbound deposit can still be looked up by its own UUID,
            # or by the tracking number of the parcel it is for.
            if self.scope.search and not any(
                (
                    self.scope.rail,
                    self.scope.state,
                    self.scope.held,
                    self.scope.currency,
                    self.scope.operation,
                )
            ):
                if self.scope.search_kind == "reference":
                    cohort |= Q(order__public_reference=self.scope.search)
                elif self.scope.search_kind == "tracking_number":
                    cohort |= Q(
                        order__delivery_request__tracking_number=self.scope.search
                    )
            rows = rows.filter(cohort)
        return rows.order_by()

    def refunds(self):
        rows = PaymentRefund.objects.filter(
            provider_mode=self.scope.mode, attempt__provider_mode=self.scope.mode
        )
        if self.scope.provider:
            rows = rows.filter(
                provider=self.scope.provider, attempt__provider=self.scope.provider
            )
        if self.has_cohort:
            rows = rows.filter(attempt_id__in=self.captures(applied=False).values("pk"))
        return rows.order_by()

    def ledger(self):
        rows = mode_ledger(self.scope.mode)
        if self.has_cohort or self.scope.provider:
            rows = rows.filter(deal_id__in=self.payouts.values("deal_id"))
        return rows.order_by()

    def revenue(self):
        # Final settlement can be authoritative even when no reallocation was
        # necessary. The immutable lifecycle event covers that zero-delta case.
        events = (
            DealEvent.objects.filter(
                deal_id=OuterRef("deal_id"),
                kind__in=(
                    "dispute_resolved",
                    "cancelled_after_funding",
                    "compensation_applied",
                ),
            )
            .order_by("created_at", "pk")
            .values("created_at")[:1]
        )
        settlements = (
            LedgerEntry.objects.filter(
                deal_id=OuterRef("deal_id"),
                transaction__provider_mode=self.scope.mode,
                transaction__key__startswith="settlement:",
            )
            .order_by("transaction__created_at")
            .values("transaction__created_at")[:1]
        )
        return (
            self.ledger()
            .filter(account="platform_commission")
            .annotate(
                recognition_at=Least(
                    F("deal__completed_at"), Subquery(events), Subquery(settlements)
                ),
            )
            .annotate(
                effective_at=Greatest("recognition_at", "transaction__created_at")
            )
        )

    @cached_property
    def figures(self):
        """Every figure but those over money still owed (``OWED_FIGURES``)."""
        scope = self.scope
        funding = mode_ledger(scope.mode).filter(
            transaction__kind="customer_payment",
            account="provider_clearing",
            amount_eur_cents__gt=0,
            attempt_id__in=scope.period(self.captures(), "succeeded_at").values("pk"),
        )
        refunds = self.refunds()
        finalized = scope.period(refunds.filter(status="succeeded"), "succeeded_at")
        revenue = self.revenue()
        ledger = self.ledger()
        bank_paid = (
            StripeDisbursementAllocation.objects.filter(
                payout_id=OuterRef("payout_id"),
                disbursement__provider_mode=scope.mode,
            )
            .annotate(
                posting_key=Concat(
                    Value("payout_bank_paid:"),
                    Cast("disbursement__public_reference", CharField()),
                )
            )
            .filter(posting_key=OuterRef("transaction__key"))
            .values("disbursement__paid_at")[:1]
        )
        paid_ledger = exclude_manual_cancellations(
            ledger.filter(
                account="traveler_payable",
                transaction__kind="payout",
                amount_eur_cents__gt=0,
            )
        ).annotate(
            settlement_at=Coalesce(Subquery(bank_paid), F("payout__paid_at")),
        )
        allocations = PayoutFundingAllocation.objects.filter(
            provider_mode=scope.mode,
            source_attempt__provider_mode=scope.mode,
            payout__provider_mode=scope.mode,
            release__isnull=True,
            payout_id__in=self.plain_payouts.values("pk"),
        )
        if scope.provider:
            allocations = allocations.filter(provider=scope.provider)
        disputes = ProviderDispute.objects.filter(
            provider_mode=scope.mode, status__in=ACTIVE_PROVIDER_DISPUTES
        )
        if scope.provider:
            disputes = disputes.filter(provider=scope.provider)
        if self.has_cohort:
            disputes = disputes.filter(
                source_attempt_id__in=self.captures(applied=False).values("pk")
            )
        metrics = {
            "payout_operations": MetricQuery(
                self.payouts.exclude(status="cancelled"),
                kind="payout",
                dzd="payout_amount_minor" if scope.rail == "manual_dzd" else "",
            ),
            "gross_funded": MetricQuery(funding),
            "deposits_collected": MetricQuery(
                funding.filter(order__purpose="posting_deposit")
            ),
            # Captures count once in gross. Commission is recognized at funding.
            "boost_commission": MetricQuery(
                ledger.filter(
                    account="platform_commission",
                    transaction__key__startswith="deal_boost_allocation:",
                ),
                sign=-1,
            ),
            "recognized_revenue": MetricQuery(
                scope.period(
                    revenue.filter(recognition_at__isnull=False), "effective_at"
                ),
                sign=-1,
            ),
            "pending_earnings": MetricQuery(
                revenue.filter(recognition_at__isnull=True), sign=-1
            ),
            "payouts_settled": MetricQuery(scope.period(paid_ledger, "settlement_at")),
            "payout_returns": MetricQuery(
                scope.period(
                    ledger.filter(
                        account="traveler_payable",
                        transaction__key__startswith="payout_bank_returned:",
                        amount_eur_cents__lt=0,
                    ),
                    "transaction__created_at",
                ),
                sign=-1,
            ),
            "connected_funds": MetricQuery(ledger.filter(account="connect_funds")),
            "bank_in_transit": MetricQuery(ledger.filter(account="payout_in_transit")),
            "source_reserved": MetricQuery(allocations, kind="allocation"),
            "provider_disputes": MetricQuery(
                disputes, "canonical_amount_eur_cents", kind="provider_dispute"
            ),
            "refunds_requested": MetricQuery(
                refunds.filter(status="pending"), kind="refund"
            ),
            "refunds_processing": MetricQuery(
                refunds.filter(status="processing"), kind="refund"
            ),
            "refunds_failed": MetricQuery(
                refunds.filter(status="failed"), kind="refund"
            ),
            "refunds_outstanding": MetricQuery(
                refunds.filter(status__in=("pending", "processing")), kind="refund"
            ),
            "refunds_finalized": MetricQuery(finalized, kind="refund"),
            "refunds_applied": MetricQuery(
                finalized.filter(attempt__is_unapplied=False), kind="refund"
            ),
            "deposits_refunded": MetricQuery(
                finalized.filter(
                    attempt__is_unapplied=False,
                    order__purpose__in=("posting_deposit", "boost"),
                ),
                kind="refund",
            ),
        }
        deposits = mode_ledger(scope.mode).filter(
            account="sender_deposit",
            order_id__in=self.captures()
            .filter(order__purpose__in=("posting_deposit", "boost"))
            .values("order_id"),
        )
        metrics["deposits_credited"] = MetricQuery(
            scope.period(
                deposits.filter(
                    transaction__kind="deposit_credit", amount_eur_cents__gt=0
                ),
                "transaction__created_at",
            )
        )
        metrics["deposits_held"] = MetricQuery(deposits, sign=-1)
        return metrics

    def paid_records(self):
        """Independent settlement evidence; preserve paid allocation after return."""
        scope = self.scope
        bank = StripeDisbursementAllocation.objects.filter(
            payout_id__in=self.plain_payouts.values("pk"),
            disbursement__provider_mode=scope.mode,
            disbursement__paid_at__isnull=False,
        )
        manual = self.plain_payouts.exclude(method="stripe_transfer").filter(
            paid_at__isnull=False
        )
        return (
            scope.period(bank, "disbursement__paid_at"),
            scope.period(manual, "paid_at"),
        )
