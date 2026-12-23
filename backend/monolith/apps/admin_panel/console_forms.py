"""Human-scale forms for the Wassla operations console.

The domain stores basis points, integer euro cents and FX micros. Operators do
not: forms accept percentages, euro amounts and a readable DZD-per-EUR rate,
then convert once at the server boundary. Domain services remain authoritative
for every financial or lifecycle decision.
"""

from __future__ import annotations

from decimal import Decimal
from uuid import uuid4

from django import forms

from apps.core.retention_policy import MAX_RETENTION_DAYS, MIN_RETENTION_DAYS
from apps.disputes.models import Dispute
from apps.finance.models import PaymentAttempt, PaymentRefund, ScheduledJob
from apps.finance.money import CURRENCY_EXPONENTS, FX_RATE_SCALE, format_rate
from apps.finance.policy import (
    MAX_EUR_DZD_RATE,
    MIN_EUR_DZD_RATE,
    requires_fx_confirmation,
)

from .permissions import ROLE_CHOICES
from .verification_inbox import (
    APPROVED,
    REASON_REQUIRED,
    REJECTED,
    RESUBMISSION_REQUESTED,
)


def decimal_to_scaled_integer(value: Decimal, scale: int, *, label: str) -> int:
    scaled = value * scale
    if scaled != scaled.to_integral_value():
        raise forms.ValidationError(
            f"{label} has more precision than Wassla can store safely."
        )
    return int(scaled)


class ConsoleForm(forms.Form):
    """Every console form, with the label colon dropped.

    Django appends a colon to each label. On a settings page that is read as
    prose rather than filled in like a database row, "Work email:" reads like a
    field name and "Work email" reads like a question, so the suffix goes.
    """

    def __init__(self, *args, **kwargs):
        kwargs.setdefault("label_suffix", "")
        super().__init__(*args, **kwargs)


class SettingsSwitch(forms.CheckboxInput):
    def __init__(self):
        super().__init__(attrs={"role": "switch"})


class JobRetryForm(ConsoleForm):
    reason = forms.CharField(
        max_length=500,
        label="Why try again now?",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Saved in the audit log.",
    )
    confirm = forms.BooleanField(
        label="Queue this job again. The facts are checked first, so nothing is done twice."
    )


class JobResolutionForm(ConsoleForm):
    resolution = forms.ChoiceField(
        choices=(
            (ScheduledJob.Resolution.RESOLVED, "Solved another way"),
            (ScheduledJob.Resolution.DISMISSED, "Not needed any more"),
            (ScheduledJob.Resolution.SUPERSEDED, "Replaced by a newer job"),
        ),
        label="How it ends",
    )
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Saved in the audit log.",
    )
    confirm = forms.BooleanField(
        label=(
            "Close this job without deleting it. “Not needed any more” also "
            "cancels its email, if it is still waiting."
        )
    )


class JobBulkActionForm(ConsoleForm):
    action = forms.ChoiceField(
        choices=(("retry", "Try again"), ("dismiss", "Close without trying again")),
        label="Action",
    )
    reason = forms.CharField(
        max_length=500,
        label="Reason for every selected job",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Saved in the audit log.",
    )
    confirm = forms.BooleanField(
        label=(
            "I looked at the selected jobs and understand this is audited. Closing an "
            "email job also cancels its message, if it is still waiting."
        )
    )


class PaymentReconcileForm(ConsoleForm):
    reason = forms.CharField(
        max_length=500,
        label="Reason for reconciliation",
        widget=forms.Textarea(attrs={"rows": 3}),
    )
    confirm = forms.BooleanField(
        label=(
            "Queue provider/refund reconciliation. This does not mark the payment paid."
        )
    )


class PaymentAttentionResolutionForm(ConsoleForm):
    resolution = forms.ChoiceField(
        choices=PaymentAttempt.OperationalResolution.choices,
        label="Resolution",
    )
    reason = forms.CharField(
        max_length=500,
        label="Investigation outcome",
        widget=forms.Textarea(attrs={"rows": 3}),
    )
    confirm = forms.BooleanField(
        label="Archive only the attention item; retain all financial records."
    )


class PaymentDispositionForm(ConsoleForm):
    """What became of a held payment, as Finance saw it at the provider (G1).

    The failure code staff reviewed travels with the form, so a payment that
    changed since is refused rather than closed on old evidence.
    """

    resolution = forms.ChoiceField(
        choices=[(c.value, c.label) for c in PaymentAttempt.HELD_DISPOSITIONS],
        widget=forms.RadioSelect,
        label="What became of the money",
    )
    return_reference = forms.CharField(
        required=False, max_length=128, label="Return transfer reference (if returned)"
    )
    returned_amount_minor = forms.IntegerField(required=False, min_value=1)
    provider_reference = forms.CharField(
        required=False,
        max_length=255,
        label="Provider payment reference",
        help_text=(
            "Required when the money was returned: the payment's id at the "
            "provider (Stripe: pi_…; Chargily: the checkout id)."
        ),
    )
    reason = forms.CharField(
        max_length=500,
        label="What you saw at the provider",
        widget=forms.Textarea(attrs={"rows": 3}),
    )
    failure_code = forms.CharField(widget=forms.HiddenInput)
    confirm = forms.BooleanField(
        label=(
            "I checked this at the provider. This is audited and lets the "
            "order take a payment again."
        )
    )

    def __init__(self, *args, returned_only: bool = False, **kwargs):
        super().__init__(*args, **kwargs)
        if returned_only:
            # Paid after an earlier decision: only returned money ends it.
            self.fields["resolution"].choices = [
                (
                    PaymentAttempt.OperationalResolution.RETURNED.value,
                    PaymentAttempt.OperationalResolution.RETURNED.label,
                )
            ]


class ReviewDecisionForm(ConsoleForm):
    """The verification inbox's one decision form, for ID and for tickets (spec 13)."""

    decision = forms.ChoiceField(
        choices=(
            (APPROVED, "Approve"),
            (RESUBMISSION_REQUESTED, "Ask for a new upload"),
            (REJECTED, "Reject"),
        ),
        widget=forms.HiddenInput,
    )
    reason = forms.CharField(
        required=False,
        max_length=2_000,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 4}),
        help_text=(
            "Required to ask for a new upload or to reject. The person reads it "
            "exactly as written."
        ),
    )
    confirm = forms.BooleanField(
        label="I reviewed the evidence and understand this decision is audited.",
    )

    def clean(self):
        cleaned = super().clean()
        if (
            cleaned.get("decision") in REASON_REQUIRED
            and not (cleaned.get("reason") or "").strip()
        ):
            self.add_error(
                "reason",
                "Say what is wrong, so the person knows what to send next time.",
            )
        return cleaned


class TicketReviewForm(ReviewDecisionForm):
    expected_leg_revision = forms.DateTimeField(widget=forms.HiddenInput)


class StaffReasonForm(ConsoleForm):
    reason = forms.CharField(
        label="Reason", max_length=500, widget=forms.Textarea(attrs={"rows": 2}),
        help_text="Saved in the audit log.",
    )


class InvitationForm(StaffReasonForm):
    field_order = ("email", "role", "communication_language", "expires_in_hours", "reason")
    communication_language = forms.ChoiceField(
        choices=(("en", "English"), ("fr", "Français"), ("ar", "العربية")),
        initial="en", required=False, label="Language of the email",
    )
    email = forms.EmailField(label="Work email")
    role = forms.ChoiceField(choices=ROLE_CHOICES, label="Role")
    expires_in_hours = forms.IntegerField(
        min_value=1,
        max_value=168,
        initial=24,
        label="The link works for",
        help_text="From 1 hour to 7 days (168).",
    )

    def clean_email(self):
        return self.cleaned_data["email"].strip().lower()


class InvitationActionForm(StaffReasonForm):
    """Cancel or replace one invitation. The view also wants the box's own value."""

    confirm = forms.BooleanField(widget=forms.CheckboxInput(attrs={"value": "yes"}))

    def __init__(self, *args, confirm_label: str, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields["confirm"].label = confirm_label


class RoleChangeForm(StaffReasonForm):
    role = forms.ChoiceField(choices=ROLE_CHOICES, label="Role")
    confirm = forms.BooleanField(
        label="I understand this replaces the staff member's current Wassla role."
    )


class StaffAccessForm(StaffReasonForm):
    enabled = forms.TypedChoiceField(
        choices=((True, "Enable access"), (False, "Disable access")),
        coerce=lambda value: value == "True",
        widget=forms.HiddenInput,
    )
    confirm = forms.BooleanField(
        label="I understand this changes whether the staff member can sign in."
    )


class TwoStepResetForm(ConsoleForm):
    """Spec 19.1: a Super Admin removes someone's second step, with a reason."""

    reason = forms.CharField(
        label="Reason",
        max_length=500,
        widget=forms.Textarea(attrs={"rows": 2}),
        help_text="Saved in the audit log, for example \"lost phone, confirmed by call\".",
    )
    confirm = forms.BooleanField(
        label="Sign this person out everywhere; they set up two-step sign-in again."
    )

    def clean_reason(self):
        reason = self.cleaned_data["reason"].strip()
        if not reason:
            raise forms.ValidationError("A reason is required.")
        return reason


def _why(label="Why you change it", note=""):
    """The reason box of a settings form."""

    return forms.CharField(
        max_length=500,
        label=label,
        help_text=f"Saved in the audit log.{note}",
        widget=forms.Textarea(attrs={"rows": 3}),
    )


class BoostEconomicsSettingsForm(ConsoleForm):
    """Wassla's commission on the Boost portion of a delivery.

    Separate from the ordinary delivery commission on purpose: a Boost is the
    sender's own extra reward, and the platform may price its cut of that
    differently from its cut of the base reward. The two are never assumed
    equal, and neither one is derived from the other.

    Like every commercial input, a change here creates a new audited settings
    revision and binds new Boost orders. A Deal that already exists
    carries the rate it was frozen with.
    """

    boost_commission_percent = forms.DecimalField(
        min_value=Decimal("0"),
        max_value=Decimal("100"),
        max_digits=5,
        decimal_places=2,
        label="Wassla fee on boosts",
    )
    reason = _why()
    confirm = forms.BooleanField(
        label="Create a new version and use it for boosts from now on."
    )

    def boost_commission_rate_bps(self) -> int:
        return decimal_to_scaled_integer(
            self.cleaned_data["boost_commission_percent"],
            100,
            label="Boost commission",
        )


class PricingSettingsForm(ConsoleForm):
    commission_percent = forms.DecimalField(
        min_value=Decimal("0"),
        max_value=Decimal("100"),
        max_digits=5,
        decimal_places=2,
        label="Wassla fee",
    )
    global_floor_eur = forms.DecimalField(
        min_value=Decimal("0.01"),
        max_digits=8,
        decimal_places=2,
        label="Lowest traveler reward",
    )
    weight_rate_eur = forms.DecimalField(
        min_value=Decimal("0"),
        max_digits=8,
        decimal_places=2,
        label="Weight rate",
    )
    volumetric_divisor = forms.IntegerField(
        min_value=1000,
        max_value=10000,
        label="Size counted as weight",
        help_text=(
            "This many cm³ count as 1 kg, when that is more than the real weight. "
            "A trip’s room stays the same."
        ),
    )
    recommendation_multiplier_percent = forms.DecimalField(
        min_value=Decimal("100"),
        max_value=Decimal("500"),
        max_digits=6,
        decimal_places=2,
        label="Suggested price",
        help_text="Compared with Wassla’s minimum. Urgency comes on top.",
    )
    reason = _why()
    confirm = forms.BooleanField(
        label="Create a new version and use it for parcels posted from now on."
    )

    def scaled_values(self) -> dict[str, int]:
        return {
            "commission_rate_bps": decimal_to_scaled_integer(
                self.cleaned_data["commission_percent"], 100, label="Commission"
            ),
            "global_floor_cents": decimal_to_scaled_integer(
                self.cleaned_data["global_floor_eur"], 100, label="Global floor"
            ),
            "weight_rate_cents_per_kg": decimal_to_scaled_integer(
                self.cleaned_data["weight_rate_eur"], 100, label="Weight rate"
            ),
            "volumetric_divisor": self.cleaned_data["volumetric_divisor"],
            "recommendation_multiplier_bps": decimal_to_scaled_integer(
                self.cleaned_data["recommendation_multiplier_percent"],
                100,
                label="Recommendation multiplier",
            ),
        }


class FxSettingsForm(ConsoleForm):
    eur_dzd_rate = forms.DecimalField(
        min_value=Decimal(MIN_EUR_DZD_RATE),
        max_value=Decimal(MAX_EUR_DZD_RATE),
        max_digits=12,
        decimal_places=6,
        label="Dinars for 1 euro",
    )
    reason = _why("Where the rate comes from, or why you change it")
    confirm = forms.BooleanField(label="Use this rate for new Chargily payments.")

    def __init__(self, *args, current_rate: Decimal, **kwargs):
        super().__init__(*args, initial={"eur_dzd_rate": current_rate}, **kwargs)
        if not self.is_bound:
            return
        try:
            proposed = self.fields["eur_dzd_rate"].clean(
                self.data.get(self.add_prefix("eur_dzd_rate"))
            )
        except forms.ValidationError:
            return  # Normal form validation shows the rate error.
        old = int(current_rate * FX_RATE_SCALE)
        new = int(proposed * FX_RATE_SCALE)
        if not requires_fx_confirmation(old, new):
            return

        # Bind the check to both quotes. Editing the amount or changing the
        # active rate invalidates the previous check.
        percent = Decimal(abs(new - old) * 100) / old
        change = f"{percent:.2f}".rstrip("0").rstrip(".")
        if change == "10":
            change = "just over 10"
        self.fields[f"confirm_fx_{old}_{new}"] = forms.BooleanField(
            label=(
                f"I checked this rate. It changes by {change}% "
                f"from {format_rate(old)} to {format_rate(new)} DZD per €1."
            ),
            error_messages={"required": "Check the rate again before saving."},
        )

    def rate_micros(self) -> int:
        return decimal_to_scaled_integer(
            self.cleaned_data["eur_dzd_rate"], FX_RATE_SCALE, label="FX rate"
        )


class ProviderSettingsForm(ConsoleForm):
    stripe_enabled = forms.BooleanField(
        required=False, label="Accept new Stripe payments", widget=SettingsSwitch,
        help_text=(
            "Off: no one can start a new payment by Stripe. Payments already "
            "started still finish."
        ),
    )
    chargily_enabled = forms.BooleanField(
        required=False, label="Allow Chargily", widget=SettingsSwitch,
        help_text="Off: dinar payments are not offered at all.",
    )
    chargily_new_checkouts = forms.BooleanField(
        required=False, label="Accept new Chargily payments", widget=SettingsSwitch,
        help_text=(
            "Works only while Chargily is allowed. Off: earlier payments are still "
            "followed and checked."
        ),
    )
    reason = _why()
    confirm = forms.BooleanField(
        label=(
            "I checked that the providers are ready. This changes what Wassla "
            "offers, not the keys or the connection."
        )
    )


class PayoutSettingsForm(ConsoleForm):
    manual_eur_enabled = forms.BooleanField(
        required=False,
        widget=SettingsSwitch,
        label="Allow euro payouts by hand",
        help_text=(
            "Off: no new set-up, and no new payment onto one. Staff can still send "
            "the payouts that senders have already paid for."
        ),
    )
    reason = _why()
    confirm = forms.BooleanField(
        label=(
            "I checked this switch. It applies from the next request and never "
            "changes existing payouts."
        )
    )


class RetentionSettingsForm(ConsoleForm):
    expected_version = forms.IntegerField(min_value=1, widget=forms.HiddenInput)
    delivery_media = forms.IntegerField(
        label="Delivery photos",
        help_text="Photos of parcels and proofs, and those added to a problem or a dispute.",
        min_value=MIN_RETENTION_DAYS,
        max_value=MAX_RETENTION_DAYS,
    )
    chat = forms.IntegerField(
        label="Messages",
        help_text="Chat and support messages about a delivery, with the files sent in them.",
        min_value=MIN_RETENTION_DAYS,
        max_value=MAX_RETENTION_DAYS,
    )
    payment_evidence = forms.IntegerField(
        label="Payment evidence",
        help_text="Proofs of payout details, and transfer receipts.",
        min_value=MIN_RETENTION_DAYS,
        max_value=MAX_RETENTION_DAYS,
    )
    contacts = forms.IntegerField(
        label="Contact details",
        help_text="The person receiving a parcel, and a guest who paid.",
        min_value=MIN_RETENTION_DAYS,
        max_value=MAX_RETENTION_DAYS,
    )
    reason = _why(note=" Leave out names, contact details and other personal information.")
    confirm = forms.BooleanField(
        label=(
            "I understand that shorter periods can permanently erase existing "
            "data at the next cleanup."
        )
    )


class MarketplaceFeaturesForm(ConsoleForm):
    """The L-series switches, saved as one audited settings revision.

    Each field is read by the server at the moment of the action it governs,
    so a change applies to the next request and never rewrites anything that
    already happened. Later packages add their own switch here beside the
    capability that reads it.
    """

    listings_enabled = forms.BooleanField(
        required=False,
        widget=SettingsSwitch,
        label="Show trips and parcels",
        help_text=(
            "Published trips and open parcels of other members. Matches for a "
            "member’s own parcel or trip stay, even when this is off."
        ),
    )
    profiles_enabled = forms.BooleanField(
        required=False,
        widget=SettingsSwitch,
        label="Show public profiles",
        help_text=(
            "Members who chose to be visible. Off hides every profile at once, and "
            "each member’s own choice is kept."
        ),
    )
    interest_daily_cap = forms.IntegerField(
        min_value=1,
        max_value=100,
        label="\u201cI can carry this\u201d per traveler",
        help_text="Each one sends the sender a notification. Counted over the last 24 hours.",
    )
    trip_fit_alerts_enabled = forms.BooleanField(
        required=False,
        widget=SettingsSwitch,
        label="Tell travelers when a new parcel fits their trip",
        help_text=(
            "Once per parcel, with the same check as Find travelers. The sender "
            "still sends the first request to carry."
        ),
    )
    trip_fit_max_travelers = forms.IntegerField(
        min_value=1,
        max_value=100,
        label="Travelers told about one parcel, at most",
        help_text="The best matches first.",
    )
    trip_fit_daily_cap = forms.IntegerField(
        min_value=1,
        max_value=50,
        label="Alerts per traveler, at most",
        help_text="Counted over the last 24 hours.",
    )
    sea_legs_enabled = forms.BooleanField(
        required=False,
        widget=SettingsSwitch,
        label="Allow trips by sea",
    )
    support_chat_enabled = forms.BooleanField(
        required=False,
        widget=SettingsSwitch,
        label="Let members write to Wassla Support in the app",
        help_text=(
            "On: every member can write to Wassla Support from their messages. "
            "Off: the app gives the support email address instead. Conversations "
            "already open can still be read and answered."
        ),
    )
    minimum_android_build = forms.IntegerField(
        min_value=0,
        max_value=100_000,
        label="Oldest Android build that still works",
        help_text=(
            "The number in brackets at the bottom of the app\u2019s Profile: 7 in 1.0.6 (7). "
            "An older app shows only \u201cUpdate Wassla to continue\u201d. Raise it only once that "
            "build is on Google Play for everyone: a number too high locks every "
            "member out. 0 stops nobody."
        ),
    )
    response_deadline_enabled = forms.BooleanField(
        required=False,
        widget=SettingsSwitch,
        label="Give a request to carry a time limit",
        help_text=(
            "Without an answer it runs out for both people, and never after the "
            "pickup time. Off: new requests have no limit, and those with one keep it."
        ),
    )
    response_hours = forms.IntegerField(
        min_value=1,
        max_value=7 * 24,
        label="Time to answer",
        help_text="For requests sent from now on.",
    )
    reminder_before_hours = forms.IntegerField(
        min_value=0,
        max_value=7 * 24 - 1,
        label="Reminder before the limit",
        help_text=(
            "To the person who must answer. 0 for no reminder. Must be shorter than "
            "the time to answer."
        ),
    )
    reason = _why()
    confirm = forms.BooleanField(
        label="I understand this changes what every member sees from the next request."
    )

    def clean(self):
        cleaned = super().clean()
        response = cleaned.get("response_hours")
        reminder = cleaned.get("reminder_before_hours")
        if response is not None and reminder is not None and reminder >= response:
            self.add_error(
                "reminder_before_hours",
                "The reminder must come before the deadline: use fewer hours than "
                "the time to answer, or 0 for no reminder.",
            )
        return cleaned


class DisputeStatusForm(ConsoleForm):
    status = forms.ChoiceField(
        choices=(
            (Dispute.Status.OPEN, "Open"),
            (Dispute.Status.AWAITING_EVIDENCE, "Awaiting evidence"),
            (Dispute.Status.UNDER_REVIEW, "Under review"),
        ),
        label="Review state",
    )
    note = forms.CharField(
        required=True,
        max_length=4_000,
        label="Operator note",
        widget=forms.Textarea(attrs={"rows": 3}),
    )


class DisputeResolutionForm(ConsoleForm):
    resolution = forms.ChoiceField(
        choices=Dispute.Resolution.choices,
        label="Resolution",
    )
    sender_refund_eur = forms.DecimalField(
        required=False,
        min_value=Decimal("0"),
        max_digits=10,
        decimal_places=2,
        label="Sender refund (€)",
        help_text="Required only for a partial split.",
    )
    traveler_payout_eur = forms.DecimalField(
        required=False,
        min_value=Decimal("0"),
        max_digits=10,
        decimal_places=2,
        label="Traveler payout (€)",
        help_text="Optional for a partial split; the settlement engine can apportion it.",
    )
    note = forms.CharField(
        required=True,
        max_length=4_000,
        label="Decision note",
        widget=forms.Textarea(attrs={"rows": 4}),
    )

    def clean(self):
        cleaned = super().clean()
        if (
            cleaned.get("resolution") == Dispute.Resolution.PARTIAL_SPLIT
            and cleaned.get("sender_refund_eur") is None
        ):
            self.add_error(
                "sender_refund_eur", "A partial split needs a refund amount."
            )
        return cleaned

    def service_values(self) -> dict:
        refund = self.cleaned_data.get("sender_refund_eur")
        payout = self.cleaned_data.get("traveler_payout_eur")
        return {
            "resolution": self.cleaned_data["resolution"],
            "sender_refund_eur_cents": (
                decimal_to_scaled_integer(refund, 100, label="Sender refund")
                if refund is not None
                else None
            ),
            "traveler_payout_eur_cents": (
                decimal_to_scaled_integer(payout, 100, label="Traveler payout")
                if payout is not None
                else None
            ),
            "note": self.cleaned_data.get("note", ""),
        }


class RefundRequestForm(ConsoleForm):
    amount_eur = forms.DecimalField(
        min_value=Decimal("0.01"),
        max_digits=10,
        decimal_places=2,
        label="Refund amount (€)",
    )
    request_id = forms.UUIDField(initial=uuid4, widget=forms.HiddenInput)
    reason = forms.ChoiceField(
        choices=[(reason, reason.label) for reason in PaymentRefund.STAFF_REASONS], label="Reason"
    )
    confirm = forms.BooleanField(
        label="I understand the provider may receive this refund request immediately."
    )

    def amount_eur_cents(self) -> int:
        return decimal_to_scaled_integer(
            self.cleaned_data["amount_eur"], 100, label="Refund amount"
        )


class ManualRefundForm(ConsoleForm):
    settled_amount_minor = forms.IntegerField(min_value=1)
    settlement_reference = forms.CharField(max_length=128, label="Settlement reference")
    settlement_note = forms.CharField(
        required=False,
        max_length=255,
        label="Note",
        widget=forms.Textarea(attrs={"rows": 3}),
    )
    confirm = forms.BooleanField(
        label="I confirm the refund was sent outside Wassla and the reference is correct."
    )


class ManualPayoutForm(ConsoleForm):
    payout_currency = forms.ChoiceField(
        choices=(("EUR", "EUR — euro"), ("DZD", "DZD — whole dinars")),
        label="Currency",
    )
    payout_amount = forms.DecimalField(
        min_value=Decimal("0.01"),
        max_digits=12,
        decimal_places=2,
        label="Amount actually sent",
    )
    reference = forms.CharField(max_length=128, label="Bank/provider reference")
    fx_rate = forms.DecimalField(
        required=False,
        min_value=Decimal("0.000001"),
        max_digits=12,
        decimal_places=6,
        label="FX rate used",
        help_text="Required by the service when the payout currency is not EUR.",
    )
    receipt_url = forms.URLField(required=False, label="Receipt URL")
    notes = forms.CharField(
        required=False,
        max_length=2_000,
        label="Notes",
        widget=forms.Textarea(attrs={"rows": 3}),
    )
    confirm = forms.BooleanField(
        label="I confirm this payout has been sent and the evidence is accurate."
    )

    def clean(self):
        cleaned = super().clean()
        amount = cleaned.get("payout_amount")
        currency = cleaned.get("payout_currency")
        if amount is not None and currency in CURRENCY_EXPONENTS:
            try:
                decimal_to_scaled_integer(
                    amount, 10 ** CURRENCY_EXPONENTS[currency], label="Payout amount"
                )
            except forms.ValidationError as exc:
                self.add_error("payout_amount", exc)
        if currency and currency != "EUR" and cleaned.get("fx_rate") is None:
            self.add_error(
                "fx_rate", "Record the exchange rate used for this settlement."
            )
        return cleaned

    def service_values(self) -> dict:
        currency = self.cleaned_data["payout_currency"]
        amount = decimal_to_scaled_integer(
            self.cleaned_data["payout_amount"],
            10 ** CURRENCY_EXPONENTS[currency],
            label="Payout amount",
        )
        rate = self.cleaned_data.get("fx_rate")
        return {
            "payout_currency": currency,
            "payout_amount_minor": amount,
            "reference": self.cleaned_data["reference"].strip(),
            "fx_rate_micros": (
                decimal_to_scaled_integer(rate, 1_000_000, label="FX rate")
                if rate is not None
                else None
            ),
            "receipt_url": self.cleaned_data.get("receipt_url", ""),
            "notes": self.cleaned_data.get("notes", ""),
        }
