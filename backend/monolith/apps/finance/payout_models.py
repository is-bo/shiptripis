"""Dormant H0 payout contracts. Provider execution belongs to H3/H4.

Imported by models.py so Django remains the only migration authority.
Financial history uses PROTECT; immutable rows reject ORM bulk mutation too.
PostgreSQL triggers installed by the constraint migration protect raw writes.
"""

import uuid

from django.conf import settings
from django.core.exceptions import ValidationError
from django.db import models
from django.db.models import Q
from django.utils import timezone


class FinancialMode(models.TextChoices):
    TEST = "test", "Test"
    LIVE = "live", "Live"
    LEGACY_UNKNOWN = "legacy_unknown", "Legacy unknown"


class ImmutableQuerySet(models.QuerySet):
    def update(self, **kwargs):
        raise ValidationError("Financial history is immutable.")

    def delete(self):
        raise ValidationError("Financial history is immutable.")

    def bulk_update(self, *args, **kwargs):
        raise ValidationError("Financial history is immutable.")


class ImmutableRecord(models.Model):
    objects = ImmutableQuerySet.as_manager()

    class Meta:
        abstract = True

    def save(self, *args, **kwargs):
        if not self._state.adding:
            raise ValidationError("Financial history is immutable.")
        return super().save(*args, **kwargs)

    def delete(self, *args, **kwargs):
        raise ValidationError("Financial history is immutable.")


def protected(model, **kwargs):
    return models.ForeignKey(model, on_delete=models.PROTECT, **kwargs)


def optional(model, **kwargs):
    return protected(model, null=True, blank=True, **kwargs)


class StripePayoutAccount(models.Model):
    public_reference = models.UUIDField(default=uuid.uuid4, unique=True, editable=False)
    traveler = protected(settings.AUTH_USER_MODEL)
    platform_id = models.CharField(max_length=255)
    provider_account_id = models.CharField(max_length=255)
    provider_mode = models.CharField(max_length=16, choices=FinancialMode.choices)
    declared_country = models.CharField(max_length=2)
    verified_country = models.CharField(max_length=2, blank=True)
    creation_operation_key = models.CharField(max_length=160, unique=True)
    status = models.CharField(max_length=24, default="setup_required")
    # H2: a safe machine reason for the current status. Never provider prose,
    # never a requirement's `errors[].reason`, which can quote what was typed.
    status_reason = models.CharField(max_length=64, blank=True)
    active = models.BooleanField(default=True)
    transfers_status = models.CharField(max_length=24, default="unrequested")
    payouts_enabled = models.BooleanField(default=False)
    details_submitted = models.BooleanField(default=False)
    requirement_codes = models.JSONField(default=list)
    # H2: `requirements.past_due` and `requirements.pending_verification` keys
    # and the deadline. Keys only; the projections stay code-shaped.
    past_due_codes = models.JSONField(default=list)
    pending_verification_codes = models.JSONField(default=list)
    requirements_deadline = models.DateTimeField(null=True, blank=True)
    # Safe error code + requirement pairs only; never Stripe's free-text reason.
    requirement_errors = models.JSONField(default=list, db_default=[])
    future_requirement_codes = models.JSONField(default=list, db_default=[])
    future_requirements_deadline = models.DateTimeField(null=True, blank=True)
    disabled_reason = models.CharField(max_length=64, blank=True)
    # H2: the four controller values H0 selected, as the provider reports them.
    # Readiness compares against the expected hash rather than trusting that an
    # account this platform once created still has the configuration it asked
    # for.
    controller_summary = models.JSONField(default=dict)
    default_currency = models.CharField(max_length=3, blank=True)
    external_account_id = models.CharField(max_length=255, blank=True)
    # Last non-empty bank destination seen, so a delete followed by a different
    # bank still triggers the bank-change notice.
    last_bank_account_id = models.CharField(
        max_length=255, blank=True, default="", db_default=""
    )
    eur_bank_present = models.BooleanField(default=False)
    setup_completed_at = models.DateTimeField(null=True, blank=True)
    requirements_notice_state = models.JSONField(default=dict, db_default={})
    readiness_checked_at = models.DateTimeField(null=True, blank=True)
    readiness_generation = models.PositiveBigIntegerField(default=0)
    payout_schedule_interval = models.CharField(max_length=16, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_stripe_payout_account"
        constraints = [
            models.UniqueConstraint(
                fields=["platform_id", "provider_mode", "provider_account_id"],
                name="fin_stripe_account_identity",
            ),
            models.UniqueConstraint(
                fields=["traveler", "platform_id", "provider_mode"],
                condition=Q(active=True),
                name="fin_stripe_one_active_account",
            ),
            models.CheckConstraint(
                condition=Q(provider_mode__in=["test", "live"]),
                name="fin_stripe_account_known_mode",
            ),
        ]


class PayoutIdentityAttestation(ImmutableRecord):
    public_reference = models.UUIDField(default=uuid.uuid4, unique=True, editable=False)
    traveler = protected(
        settings.AUTH_USER_MODEL, related_name="payout_identity_attestations"
    )
    kyc_submission = protected("kyc.KycSubmission")
    given_name_encrypted = models.TextField()
    family_name_encrypted = models.TextField()
    aliases_encrypted = models.TextField()
    script_metadata = models.CharField(max_length=64, blank=True)
    attested_by = protected(
        settings.AUTH_USER_MODEL, related_name="payout_attestations_made"
    )
    policy_version = models.CharField(max_length=64)
    attested_at = models.DateTimeField(default=timezone.now)
    supersedes = optional("self", related_name="successors")

    class Meta:
        db_table = "finance_payout_identity_attestation"


class PayoutIdentityRevocation(ImmutableRecord):
    attestation = models.OneToOneField(
        PayoutIdentityAttestation, on_delete=models.PROTECT, related_name="revocation"
    )
    actor = protected(settings.AUTH_USER_MODEL)
    reason_code = models.CharField(max_length=64)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_payout_identity_revocation"


class PayoutIdentityReviewAssignment(models.Model):
    public_reference = models.UUIDField(default=uuid.uuid4, unique=True, editable=False)
    traveler = protected(
        settings.AUTH_USER_MODEL, related_name="payout_identity_reviews"
    )
    reviewer = protected(
        settings.AUTH_USER_MODEL, related_name="assigned_payout_identity_reviews"
    )
    kyc_submission = protected("kyc.KycSubmission")
    assigned_by = protected(
        settings.AUTH_USER_MODEL, related_name="payout_identity_assignments_made"
    )
    created_at = models.DateTimeField(auto_now_add=True)
    closed_at = models.DateTimeField(null=True)

    class Meta:
        db_table = "finance_payout_identity_review_assignment"


class PayoutEvidence(ImmutableRecord):
    """Immutable metadata for encrypted objects in the private payout store."""

    public_reference = models.UUIDField(default=uuid.uuid4, unique=True, editable=False)
    owner = protected(settings.AUTH_USER_MODEL)
    purpose = models.CharField(
        max_length=24,
        choices=[
            (v, v) for v in ("account_document", "transfer_receipt", "return_evidence")
        ],
    )
    logical_store = models.CharField(max_length=24, default="payout", editable=False)
    object_key = models.CharField(max_length=512, blank=True)
    encryption_key_id = models.CharField(max_length=64, blank=True)
    digest = models.CharField(max_length=64, blank=True)
    mime_type = models.CharField(max_length=64, blank=True)
    size_bytes = models.PositiveBigIntegerField(null=True)
    upload_state = models.CharField(max_length=16, default="unconfigured")
    retention_class = models.CharField(max_length=32, default="payout_financial")
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_payout_evidence"
        constraints = [
            models.CheckConstraint(
                condition=Q(logical_store="payout"), name="fin_payout_evidence_store"
            )
        ]


class DzdPayoutProfileRevision(ImmutableRecord):
    """One immutable manual-payout profile revision (DZD postal or EUR bank).

    The historical class and table name are kept; `currency` tells the two
    account shapes apart and the check constraint keeps each row exclusively
    one shape.
    """

    public_reference = models.UUIDField(default=uuid.uuid4, unique=True, editable=False)
    method = protected("finance.TravelerPayoutMethod", related_name="dzd_revisions")
    sequence = models.PositiveIntegerField()
    currency = models.CharField(max_length=3, default="DZD")
    first_name_encrypted = models.TextField()
    last_name_encrypted = models.TextField()
    ccp_number_encrypted = models.TextField(blank=True, default="")
    ccp_key_encrypted = models.TextField(blank=True, default="")
    rip_encrypted = models.TextField(blank=True, default="")
    ccp_last_four = models.CharField(max_length=4, blank=True, default="")
    rip_last_four = models.CharField(max_length=4, blank=True, default="")
    bank_country = models.CharField(max_length=2, blank=True, default="")
    iban_encrypted = models.TextField(blank=True, default="")
    bic_encrypted = models.TextField(blank=True, default="")
    bank_name_encrypted = models.TextField(blank=True, default="")
    iban_last_four = models.CharField(max_length=4, blank=True, default="")
    account_fingerprint = models.CharField(max_length=64, db_index=True)
    evidence = optional(PayoutEvidence)
    identity_attestation = optional(PayoutIdentityAttestation)
    status = models.CharField(max_length=24, default="pending_review")
    submitted_at = models.DateTimeField(default=timezone.now)

    class Meta:
        db_table = "finance_dzd_profile_revision"
        constraints = [
            models.UniqueConstraint(
                fields=["method", "sequence"], name="fin_dzd_profile_sequence"
            ),
            models.CheckConstraint(
                condition=Q(
                    currency="DZD",
                    bank_country="",
                    iban_encrypted="",
                    bic_encrypted="",
                    bank_name_encrypted="",
                    iban_last_four="",
                )
                & ~Q(ccp_number_encrypted="")
                & ~Q(ccp_key_encrypted="")
                & ~Q(rip_encrypted="")
                | Q(
                    currency="EUR",
                    ccp_number_encrypted="",
                    ccp_key_encrypted="",
                    rip_encrypted="",
                    ccp_last_four="",
                    rip_last_four="",
                )
                & ~Q(bank_country="")
                & ~Q(iban_encrypted="")
                & ~Q(bic_encrypted="")
                & ~Q(bank_name_encrypted="")
                & ~Q(iban_last_four=""),
                name="fin_manual_profile_currency_fields",
            ),
        ]


class PayoutProfileReview(ImmutableRecord):
    profile = protected(DzdPayoutProfileRevision, related_name="reviews")
    reviewer = protected(settings.AUTH_USER_MODEL)
    identity_attestation = protected(PayoutIdentityAttestation)
    status = models.CharField(
        max_length=24,
        choices=[(v, v) for v in ("approved", "rejected", "needs_attention")],
    )
    reason_code = models.CharField(max_length=64)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_payout_profile_review"


class PayoutMethodVersion(ImmutableRecord):
    public_reference = models.UUIDField(default=uuid.uuid4, unique=True, editable=False)
    method = protected("finance.TravelerPayoutMethod", related_name="versions")
    sequence = models.PositiveIntegerField()
    rail = models.CharField(max_length=20)
    currency = models.CharField(max_length=3)
    country = models.CharField(max_length=2, blank=True)
    stripe_account = optional(StripePayoutAccount)
    dzd_profile_revision = optional(DzdPayoutProfileRevision)
    policy_version = models.CharField(max_length=64)
    consent_at = models.DateTimeField()
    created_by = optional(settings.AUTH_USER_MODEL)
    source = models.CharField(max_length=32, default="traveler")
    content_hash = models.CharField(max_length=64)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_payout_method_version"
        constraints = [
            models.UniqueConstraint(
                fields=["method", "sequence"], name="fin_method_version_sequence"
            ),
            models.CheckConstraint(
                condition=Q(
                    rail="manual",
                    currency__in=["DZD", "EUR"],
                    stripe_account__isnull=True,
                )
                | Q(
                    rail="stripe_transfer",
                    currency="EUR",
                    dzd_profile_revision__isnull=True,
                ),
                name="fin_method_version_pairing",
            ),
        ]


class PayoutAmountRevision(ImmutableRecord):
    payout = protected("finance.Payout", related_name="amount_revisions")
    revision = models.PositiveIntegerField()
    previous_amount_eur_cents = models.PositiveBigIntegerField()
    amount_eur_cents = models.PositiveBigIntegerField()
    previous_settlement_amount_minor = models.PositiveBigIntegerField(null=True)
    settlement_amount_minor = models.PositiveBigIntegerField(null=True)
    fx_rate_micros = models.PositiveBigIntegerField(null=True)
    fx_settings_version = optional("core.BusinessSettingsVersion")
    settlement_reference = models.CharField(max_length=160)
    ledger_transaction = optional("finance.LedgerTransaction")
    actor = optional(settings.AUTH_USER_MODEL)
    reason_code = models.CharField(max_length=64)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_payout_amount_revision"
        constraints = [
            models.UniqueConstraint(
                fields=["payout", "revision"], name="fin_amount_revision_sequence"
            ),
            models.UniqueConstraint(
                fields=["payout", "settlement_reference"],
                name="fin_amount_revision_decision",
            ),
        ]


class PayoutInstructionAmendment(ImmutableRecord):
    payout = protected("finance.Payout", related_name="instruction_amendments")
    sequence = models.PositiveIntegerField()
    old_version = protected(PayoutMethodVersion, related_name="amendments_from")
    new_version = protected(PayoutMethodVersion, related_name="amendments_to")
    traveler = protected(settings.AUTH_USER_MODEL, related_name="payout_confirmations")
    confirmed_at = models.DateTimeField()
    reviewed_by = protected(
        settings.AUTH_USER_MODEL, related_name="payout_amendment_reviews"
    )
    reason_code = models.CharField(max_length=64)
    expected_state = models.CharField(max_length=16)
    expected_state_version = models.PositiveBigIntegerField()
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_payout_instruction_amendment"
        constraints = [
            models.UniqueConstraint(
                fields=["payout", "sequence"], name="fin_instruction_sequence"
            )
        ]


class PayoutInstructionConfirmation(ImmutableRecord):
    public_reference = models.UUIDField(default=uuid.uuid4, unique=True, editable=False)
    payout = protected("finance.Payout", related_name="instruction_confirmations")
    new_version = protected(PayoutMethodVersion)
    destination_fingerprint = models.CharField(max_length=64, blank=True, default="")
    traveler = protected(settings.AUTH_USER_MODEL)
    expected_state_version = models.PositiveBigIntegerField()
    confirmed_at = models.DateTimeField(default=timezone.now)

    class Meta:
        db_table = "finance_payout_instruction_confirmation"


class PayoutAttempt(models.Model):
    class Status(models.TextChoices):
        PREPARED = "prepared", "Prepared"
        DISPATCH_COMMITTED = "dispatch_committed", "Dispatch committed"
        UNKNOWN = "unknown", "Unknown"
        ACCEPTED = "accepted", "Accepted"
        SENT = "sent", "Sent"
        SUCCEEDED = "succeeded", "Succeeded"
        FAILED = "failed", "Failed"
        RETURNED = "returned", "Returned"
        CANCELLED = "cancelled", "Cancelled"

    payout = protected("finance.Payout", related_name="attempts")
    sequence = models.PositiveIntegerField()
    instruction_version = protected(PayoutMethodVersion)
    amount_revision = optional(PayoutAmountRevision)
    amount_eur_cents = models.PositiveBigIntegerField()
    currency = models.CharField(max_length=3)
    rail = models.CharField(max_length=20)
    provider_mode = models.CharField(max_length=16, choices=FinancialMode.choices)
    status = models.CharField(
        max_length=24, choices=Status.choices, default=Status.PREPARED
    )
    idempotency_key = models.CharField(max_length=160, unique=True)
    request_fingerprint = models.CharField(max_length=64)
    operator = optional(settings.AUTH_USER_MODEL)
    fencing_generation = models.PositiveBigIntegerField(default=0)
    committed_at = models.DateTimeField(null=True)
    result_at = models.DateTimeField(null=True)
    failure_code = models.CharField(max_length=64, blank=True)
    provider_request_id = models.CharField(max_length=255, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_payout_attempt"
        constraints = [
            models.UniqueConstraint(
                fields=["payout"],
                condition=Q(status="prepared"),
                name="fin_payout_one_prepared_attempt",
            ),
            models.UniqueConstraint(
                fields=["payout", "sequence"], name="fin_payout_attempt_sequence"
            ),
            models.UniqueConstraint(
                fields=["payout"],
                condition=Q(
                    status__in=["dispatch_committed", "unknown", "accepted", "sent"]
                ),
                name="fin_payout_one_committed_attempt",
            ),
            models.CheckConstraint(
                condition=Q(amount_eur_cents__gt=0), name="fin_payout_attempt_positive"
            ),
            models.CheckConstraint(
                condition=Q(rail="manual", currency__in=["DZD", "EUR"])
                | Q(rail="stripe_transfer", currency="EUR"),
                name="fin_payout_attempt_pairing",
            ),
            models.CheckConstraint(
                condition=Q(provider_mode__in=["test", "live"]),
                name="fin_payout_attempt_known_mode",
            ),
        ]


class ManualPayoutReceipt(ImmutableRecord):
    attempt = protected(PayoutAttempt, related_name="manual_receipts")
    evidence = models.OneToOneField(PayoutEvidence, on_delete=models.PROTECT)
    revision = models.PositiveIntegerField()
    operator = protected(settings.AUTH_USER_MODEL)
    completed_attested = models.BooleanField(default=False)
    recorded_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_manual_payout_receipt"
        constraints = [
            models.UniqueConstraint(
                fields=["attempt", "revision"], name="fin_manual_receipt_revision"
            )
        ]


class PayoutProviderOperation(models.Model):
    public_reference = models.UUIDField(default=uuid.uuid4, unique=True, editable=False)
    attempt = optional(PayoutAttempt, related_name="operations")
    method = optional("finance.TravelerPayoutMethod")
    kind = models.CharField(
        max_length=24,
        choices=[
            (v, v)
            for v in (
                "account_create",
                "transfer_create",
                "bank_payout_create",
                "transfer_reverse",
                "bank_payout_cancel",
            )
        ],
    )
    account_scope = models.CharField(max_length=255)
    provider_mode = models.CharField(max_length=16, choices=FinancialMode.choices)
    sequence = models.PositiveIntegerField()
    idempotency_key = models.CharField(max_length=160, unique=True)
    request_fingerprint = models.CharField(max_length=64)
    # Browser-created Stripe account token bound to an in-flight `account_create`
    # intent so replays send the original token; cleared once settled.
    account_token = models.CharField(
        max_length=255, blank=True, default="", db_default=""
    )
    provider_object_id = models.CharField(max_length=255, blank=True)
    provider_request_id = models.CharField(max_length=255, blank=True)
    status = models.CharField(
        max_length=16,
        default="prepared",
        choices=[
            (v, v)
            for v in (
                "prepared",
                "committed",
                "unknown",
                "accepted",
                "failed",
                "reconciled",
            )
        ],
    )
    amount_minor = models.PositiveBigIntegerField(null=True)
    currency = models.CharField(max_length=3, blank=True)
    retry_after = models.DateTimeField(null=True)
    first_request_at = models.DateTimeField(null=True)
    last_request_at = models.DateTimeField(null=True)
    response_code = models.PositiveSmallIntegerField(null=True)
    created_at = models.DateTimeField(auto_now_add=True)
    # --- H3 execution links and safe provider facts -----------------------
    #: The exact source slice a `transfer_create` moves. One Transfer per
    #: allocation, so a payout supported by several Stripe charges creates
    #: several Transfers whose amounts sum to the obligation.
    funding_allocation = models.ForeignKey(
        "finance.PayoutFundingAllocation",
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="operations",
    )
    #: The bank payout a `bank_payout_create` / `bank_payout_cancel` belongs to.
    disbursement = models.ForeignKey(
        "finance.StripeDisbursement",
        null=True,
        blank=True,
        on_delete=models.PROTECT,
        related_name="operations",
    )
    #: The provider's own status word for the object, kept as reported so a
    #: later reconciliation can tell `pending` from `in_transit` without
    #: re-deriving it from local state.
    provider_object_status = models.CharField(max_length=32, blank=True)
    #: Safe balance-transaction references for cash reconciliation. Ids only.
    balance_transaction_id = models.CharField(max_length=255, blank=True)
    destination_payment_id = models.CharField(max_length=255, blank=True)
    #: Cumulative reversed amount on a Transfer, bounded by its own amount.
    amount_reversed_minor = models.PositiveBigIntegerField(default=0)
    failure_code = models.CharField(max_length=64, blank=True)
    #: Monotonic observation guard, same contract as the account snapshot.
    observation_generation = models.PositiveBigIntegerField(default=0)
    last_observed_at = models.DateTimeField(null=True, blank=True)
    reconciled_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        db_table = "finance_payout_provider_operation"
        constraints = [
            models.UniqueConstraint(
                fields=["attempt", "sequence"],
                condition=Q(attempt__isnull=False),
                name="fin_payout_operation_sequence",
            ),
            models.UniqueConstraint(
                fields=["method", "sequence"],
                condition=Q(method__isnull=False),
                name="fin_account_operation_sequence",
            ),
            models.CheckConstraint(
                condition=Q(attempt__isnull=False, method__isnull=True)
                | Q(attempt__isnull=True, method__isnull=False, kind="account_create"),
                name="fin_payout_operation_owner",
            ),
            models.UniqueConstraint(
                fields=["kind", "account_scope", "provider_mode", "provider_object_id"],
                condition=~Q(provider_object_id=""),
                name="fin_payout_operation_identity",
            ),
            models.CheckConstraint(
                condition=Q(provider_mode__in=["test", "live"]),
                name="fin_payout_operation_known_mode",
            ),
        ]


class PayoutFundingAllocation(ImmutableRecord):
    allocation_key = models.CharField(max_length=160, unique=True)
    payout = protected("finance.Payout", related_name="funding_allocations")
    attempt = optional(PayoutAttempt)
    source_attempt = protected(
        "finance.PaymentAttempt", related_name="payout_allocations"
    )
    source_charge_id = models.CharField(max_length=255, blank=True)
    provider = models.CharField(max_length=16)
    provider_mode = models.CharField(max_length=16, choices=FinancialMode.choices)
    purpose = models.CharField(max_length=24)
    currency = models.CharField(max_length=3)
    amount_eur_cents = models.PositiveBigIntegerField()
    unavailable_reason = models.CharField(max_length=64, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_payout_funding_allocation"
        constraints = [
            models.CheckConstraint(
                condition=Q(amount_eur_cents__gt=0),
                name="fin_payout_allocation_positive",
            )
        ]


class FinanceHold(models.Model):
    deal = optional("deals.Deal", related_name="finance_holds")
    payout = optional("finance.Payout", related_name="holds")
    account = optional(StripePayoutAccount, related_name="holds")
    source_attempt = optional("finance.PaymentAttempt", related_name="finance_holds")
    kind = models.CharField(
        max_length=24,
        choices=[
            (v, v)
            for v in (
                "dispute",
                "provider_dispute",
                "fraud",
                "refund",
                "compliance",
                "treasury",
                "manual",
            )
        ],
    )
    reason_code = models.CharField(max_length=64)
    source_reference = models.CharField(max_length=160)
    amount_exposure_eur_cents = models.PositiveBigIntegerField(null=True)
    provider_amount_minor = models.PositiveBigIntegerField(null=True, blank=True)
    provider_currency = models.CharField(max_length=3, null=True, blank=True)
    opened_by = optional(settings.AUTH_USER_MODEL, related_name="finance_holds_opened")
    opened_at = models.DateTimeField(default=timezone.now)
    cleared_by = optional(
        settings.AUTH_USER_MODEL, related_name="finance_holds_cleared"
    )
    cleared_at = models.DateTimeField(null=True)
    generation = models.PositiveBigIntegerField(default=1)

    class Meta:
        db_table = "finance_hold"
        indexes = [
            models.Index(fields=["payout", "cleared_at"], name="fin_hold_active_payout")
        ]
        constraints = [
            models.CheckConstraint(
                condition=(
                    Q(
                        deal__isnull=False,
                        payout__isnull=True,
                        account__isnull=True,
                        source_attempt__isnull=True,
                    )
                    | Q(
                        deal__isnull=True,
                        payout__isnull=False,
                        account__isnull=True,
                        source_attempt__isnull=True,
                    )
                    | Q(
                        deal__isnull=True,
                        payout__isnull=True,
                        account__isnull=False,
                        source_attempt__isnull=True,
                    )
                    | Q(
                        deal__isnull=True,
                        payout__isnull=True,
                        account__isnull=True,
                        source_attempt__isnull=False,
                    )
                ),
                name="fin_hold_exactly_one_scope",
            )
        ]


class ProviderDispute(models.Model):
    #: A dispute's final outcomes. Nothing more happens to a dispute in one of these.
    CLOSED_STATUSES = ("won", "lost", "warning_closed")

    provider = models.CharField(max_length=16)
    platform_id = models.CharField(max_length=255)
    provider_mode = models.CharField(max_length=16, choices=FinancialMode.choices)
    provider_object_id = models.CharField(max_length=255)
    source_attempt = optional("finance.PaymentAttempt")
    source_charge_id = models.CharField(max_length=255, blank=True)
    amount_minor = models.PositiveBigIntegerField()
    currency = models.CharField(max_length=3)
    canonical_amount_eur_cents = models.PositiveBigIntegerField(null=True)
    status = models.CharField(max_length=32)
    funds_withdrawn_reference = models.CharField(max_length=255, blank=True)
    funds_reinstated_reference = models.CharField(max_length=255, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_provider_dispute"
        constraints = [
            models.UniqueConstraint(
                fields=[
                    "provider",
                    "platform_id",
                    "provider_mode",
                    "provider_object_id",
                ],
                name="fin_provider_dispute_identity",
            )
        ]


class PayoutEvent(ImmutableRecord):
    event_uuid = models.UUIDField(default=uuid.uuid4, unique=True, editable=False)
    payout = protected("finance.Payout", related_name="events")
    sequence = models.PositiveBigIntegerField()
    previous_state = models.CharField(max_length=16, blank=True)
    new_state = models.CharField(max_length=16)
    reason_code = models.CharField(max_length=64)
    actor = optional(settings.AUTH_USER_MODEL)
    source = models.CharField(max_length=32, default="system")
    operation = optional(PayoutProviderOperation)
    evidence = optional(PayoutEvidence)
    ledger_transaction = optional("finance.LedgerTransaction")
    occurred_at = models.DateTimeField(default=timezone.now)
    recorded_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_payout_event"
        constraints = [
            models.UniqueConstraint(
                fields=["payout", "sequence"], name="fin_payout_event_sequence"
            )
        ]


# ---------------------------------------------------------------------------
# H3 — EUR execution: bank disbursements and funding-reservation releases
# ---------------------------------------------------------------------------


class PayoutFundingRelease(ImmutableRecord):
    """A reserved source slice handed back because its dispatch never executed.

    `PayoutFundingAllocation` is immutable — it is the record that a specific
    number of cents from a specific Stripe charge was earmarked for a specific
    Payout. It is therefore never edited or deleted to "give the money back".
    Instead this append-only row says the reservation no longer binds, and every
    capacity calculation subtracts released allocations.

    A release is only ever written for an allocation whose provider operation
    was *definitively rejected before execution*. An ambiguous or accepted
    transfer keeps its reservation, because the cents may already be gone.
    """

    allocation = models.OneToOneField(
        PayoutFundingAllocation, on_delete=models.PROTECT, related_name="release"
    )
    reason_code = models.CharField(max_length=64)
    actor = optional(settings.AUTH_USER_MODEL)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_payout_funding_release"


class StripeDisbursement(models.Model):
    """One connected-account bank payout: `acct_…` → the Traveler's bank.

    Deliberately a separate object from the platform Transfer. A Transfer moves
    ShipTrip's money into the connected account's Stripe balance; a bank payout
    moves that balance to an IBAN. They fail independently, they are reconciled
    from different account scopes, and a Traveler is only paid when *this* one
    reaches `paid`. A failed bank payout is retried by creating another
    disbursement — never by creating the Transfer again.
    """

    class Status(models.TextChoices):
        PLANNED = "planned", "Planned"
        COMMITTED = "committed", "Dispatch committed"
        UNKNOWN = "unknown", "Unknown"
        PENDING = "pending", "Pending at provider"
        IN_TRANSIT = "in_transit", "In transit"
        PAID = "paid", "Paid"
        FAILED = "failed", "Failed"
        CANCELED = "canceled", "Canceled"
        RETURNED = "returned", "Returned after paid"

    #: Statuses in which money is still externally exposed.
    LIVE_STATUSES = ("committed", "unknown", "pending", "in_transit", "paid")
    #: Statuses in which the transferred funds are back in the connected
    #: account's balance and a further bank attempt is legitimate.
    RECOVERED_STATUSES = ("failed", "canceled", "returned")

    public_reference = models.UUIDField(default=uuid.uuid4, unique=True, editable=False)
    account = protected(StripePayoutAccount, related_name="disbursements")
    provider_mode = models.CharField(max_length=16, choices=FinancialMode.choices)
    currency = models.CharField(max_length=3, default="EUR")
    amount_minor = models.PositiveBigIntegerField()
    method = models.CharField(max_length=16, default="standard")
    #: The opaque `ba_…` external account this disbursement was addressed to.
    #: Never the IBAN, never the holder, never the bank object.
    external_account_id = models.CharField(max_length=255, blank=True)
    status = models.CharField(
        max_length=16, choices=Status.choices, default=Status.PLANNED
    )
    provider_payout_id = models.CharField(max_length=255, blank=True)
    balance_transaction_id = models.CharField(max_length=255, blank=True)
    failure_balance_transaction_id = models.CharField(max_length=255, blank=True)
    failure_code = models.CharField(max_length=64, blank=True)
    arrival_estimate = models.DateTimeField(null=True, blank=True)
    #: Monotonic guard so a slower older GET cannot regress a newer observation.
    observation_generation = models.PositiveBigIntegerField(default=0)
    last_observed_at = models.DateTimeField(null=True, blank=True)
    submitted_at = models.DateTimeField(null=True, blank=True)
    paid_at = models.DateTimeField(null=True, blank=True)
    failed_at = models.DateTimeField(null=True, blank=True)
    returned_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_stripe_disbursement"
        indexes = [
            models.Index(fields=["status", "created_at"], name="fin_disb_status_idx"),
            models.Index(
                fields=["account", "-created_at"], name="fin_disb_account_idx"
            ),
        ]
        constraints = [
            models.UniqueConstraint(
                fields=["account", "provider_mode", "provider_payout_id"],
                condition=~Q(provider_payout_id=""),
                name="fin_disbursement_provider_identity",
            ),
            models.CheckConstraint(
                condition=Q(amount_minor__gt=0), name="fin_disbursement_positive"
            ),
            models.CheckConstraint(
                condition=Q(currency__in=["EUR", "GBP", "USD", "CAD", "CHF"], method="standard"),
                name="fin_disbursement_rail",
            ),
            models.CheckConstraint(
                condition=Q(provider_mode__in=["test", "live"]),
                name="fin_disbursement_known_mode",
            ),
            models.CheckConstraint(
                condition=~Q(status="paid") | Q(paid_at__isnull=False),
                name="fin_disbursement_paid_requires_timestamp",
            ),
        ]


class StripeDisbursementAllocation(models.Model):
    """Exactly how many cents of one bank payout belong to one local Payout.

    H0 permits accumulating several sub-minimum obligations for the same
    Traveler/account/mode/currency into one disbursement. H3 creates exactly one
    allocation per disbursement and keeps the model general, so the accumulation
    case is a scheduling change rather than a schema change. In every case the
    allocations must sum to the disbursement total.
    """

    disbursement = protected(StripeDisbursement, related_name="allocations")
    payout = protected("finance.Payout", related_name="disbursement_allocations")
    attempt = optional(PayoutAttempt, related_name="disbursement_allocations")
    amount_eur_cents = models.PositiveBigIntegerField()
    active = models.BooleanField(default=True)
    released_reason = models.CharField(max_length=64, blank=True)
    released_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = "finance_stripe_disbursement_allocation"
        constraints = [
            models.UniqueConstraint(
                fields=["disbursement", "payout"],
                name="fin_disbursement_allocation_unique",
            ),
            models.UniqueConstraint(
                fields=["payout"],
                condition=Q(active=True),
                name="fin_payout_one_active_disbursement",
            ),
            models.CheckConstraint(
                condition=Q(amount_eur_cents__gt=0),
                name="fin_disbursement_allocation_positive",
            ),
            models.CheckConstraint(
                condition=Q(active=True, released_at__isnull=True, released_reason="")
                | Q(active=False, released_at__isnull=False),
                name="fin_disbursement_allocation_release_complete",
            ),
        ]
