"""Versioned preference/profile commands. No provider or storage I/O."""

import hashlib
import json

from django.conf import settings
from django.core.exceptions import PermissionDenied, ValidationError
from django.db import transaction
from django.utils import timezone
from django.views.decorators.debug import sensitive_variables

from apps.accounts.models import User
from apps.accounts.permissions import EMAIL_VERIFICATION_REQUIRED
from apps.admin_panel.permissions import has_all_admin_permissions
from apps.admin_panel.services import record_admin_action
from apps.core.business_settings import NoActiveBusinessSettings
from apps.kyc.models import KycSubmission
from .payout_evidence_retention import require_available_evidence
from .models import (
    TravelerPayoutMethod,
    PayoutMethodVersion,
    DzdPayoutProfileRevision,
    PayoutIdentityAttestation,
    PayoutIdentityReviewAssignment,
    PayoutIdentityRevocation,
    PayoutEvidence,
)
from .payout_manual_eur import (
    MANUAL_EUR_COUNTRIES,
    ManualEurPayoutsDisabled,
    manual_eur_enabled,
    validate_manual_eur_bank,
)
from .policy import InvalidPaymentPolicy, phase3_policy
from .sensitive_data import (
    account_fingerprint,
    decrypt,
    encrypt,
    manual_eur_account_fingerprint,
    postal_account,
    postal_account_masks,
)

POLICY_VERSION = "payout_profile_v1"


class PayoutProfilesDisabled(PermissionDenied):
    """This deployment has payout profiles switched off."""

    code = "payout_profiles_disabled"


class DzdPreferenceUnavailable(PermissionDenied):
    code = "payout_dzd_unavailable"


def dzd_preference_available(policy=None):
    try:
        return (policy or phase3_policy()).providers.chargily_enabled
    except (NoActiveBusinessSettings, InvalidPaymentPolicy):
        return False


class TravelerRequired(PermissionDenied):
    """Payout setup belongs to an active traveler account."""

    code = "payout_traveler_required"


class EmailVerificationRequired(PermissionDenied):
    """Payout setup is written only by an account whose email is confirmed (L18A)."""

    code = EMAIL_VERIFICATION_REQUIRED


def require_profiles():
    if not settings.PAYOUT_PROFILES_ENABLED:
        raise PayoutProfilesDisabled("Payout profiles are disabled.")


def member_refusal(user):
    """Why this account may not write payout setup now, or None.

    The one answer: an active traveler, not banned, with a confirmed email.
    A write asks it of the User row it has locked, so a ban, a role change or
    an email unconfirmed by staff that committed first is the one it sees; the
    read model asks it for the reason it reports.
    """
    if not (user.is_active and not user.is_banned and user.role in ("traveler", "both")):
        return TravelerRequired("Traveler access required.")
    if not user.is_email_verified:
        return EmailVerificationRequired("Confirm your email address first.")
    return None


def require_capabilities(actor, *codes):
    require_profiles()
    if not has_all_admin_permissions(actor, *codes):
        raise PermissionDenied("Payout capability required.")


def _traveler(user):
    """`user`, as the caller read or locked it, if payout setup is open to it now."""
    require_profiles()
    refusal = member_refusal(user)
    if refusal is not None:
        raise refusal
    return user


def _method(actor, currency, expected_revision):
    from apps.core.financial_locks import lock_payout_method_set

    # A fixed row exists for each preference once set. Serialize initial insert
    # with the user witness, then the method set funding also takes; funding
    # never acquires User after Payout. Eligibility is read on that locked row.
    user = _traveler(User.objects.select_for_update(no_key=True).get(pk=actor.pk))
    lock_payout_method_set(user.pk)
    if currency not in ("EUR", "DZD"):
        raise ValidationError("Unsupported payout currency.")
    method = TravelerPayoutMethod.objects.filter(
        traveler=user, currency=currency
    ).first()
    if method is None:
        method = TravelerPayoutMethod.objects.create(
            traveler=user,
            currency=currency,
            method="manual" if currency == "DZD" else "stripe_connect",
        )
    method = TravelerPayoutMethod.objects.select_for_update(no_key=True).get(
        pk=method.pk
    )
    if type(expected_revision) is not int or method.revision != expected_revision:
        raise ValidationError("Payout method revision conflict.")
    return method


def _rail_for(method) -> str:
    return "manual" if method.method == "manual" else "stripe_transfer"


def _version(method, *, actor, country="", profile=None):
    sequence = (
        method.versions.order_by("-sequence").values_list("sequence", flat=True).first()
        or 0
    ) + 1
    content = [
        str(method.public_reference),
        sequence,
        method.currency,
        country,
        str(profile.public_reference) if profile else None,
        POLICY_VERSION,
    ]
    return PayoutMethodVersion.objects.create(
        method=method,
        sequence=sequence,
        rail=_rail_for(method),
        currency=method.currency,
        country=country,
        dzd_profile_revision=profile,
        policy_version=POLICY_VERSION,
        consent_at=timezone.now(),
        created_by=actor,
        content_hash=hashlib.sha256(json.dumps(content).encode()).hexdigest(),
    )


def _refuse_during_creation(method, enabled, country):
    """The freeze: no change of the euro declaration while its account is being created.

    Read on the locked method row, the same lock onboarding records its
    creation intent under, so a change and an intent always see each other.
    A write that changes neither "enabled" nor the country passes.
    """
    from .payout_accounts import SetupInProgress, creation_in_progress, current_creation

    version = method.current_version
    saved = version.country if version else ""
    changes = enabled != method.enabled or (
        enabled and str(country or "").strip().upper() != saved
    )
    if changes and creation_in_progress(current_creation(method)):
        raise SetupInProgress("A Stripe account is being created for this payout method.")


@transaction.atomic
def set_preference(
    *,
    actor,
    currency,
    enabled,
    expected_revision,
    country="",
    consent_policy=POLICY_VERSION,
):
    if type(enabled) is not bool or consent_policy != POLICY_VERSION:
        raise ValidationError(
            "Explicit current policy consent and boolean preference required."
        )
    method = _method(actor, currency, expected_revision)
    if currency == "DZD" and enabled and not dzd_preference_available():
        raise DzdPreferenceUnavailable("DZD is unavailable for future payout preferences.")
    if currency == "EUR":
        _refuse_during_creation(method, enabled, country)
    if currency == "DZD":
        # The account country belongs to the EUR rail. A DZD manual instruction
        # is Algeria-side, and stamping another country onto its version would
        # make the snapshot say something untrue about the destination; the
        # profile version records DZ itself.
        desired_country = ""
        desired_method = "manual"
    elif enabled:
        from .payout_accounts import allowed_countries, require_supported_country

        code = str(country or "").strip().upper()
        if code in allowed_countries():
            desired_country = code
            desired_method = "stripe_connect"
        elif code in MANUAL_EUR_COUNTRIES:
            if not manual_eur_enabled():
                raise ManualEurPayoutsDisabled("Manual euro payouts are disabled.")
            desired_country = code
            desired_method = "manual"
        else:
            # H2 owns the Stripe country decision; the same refusal covers a
            # country neither open for Stripe nor eligible for manual payout.
            desired_country = require_supported_country(code)
            desired_method = "stripe_connect"
    else:
        desired_country = method.current_version.country if method.current_version_id else ""
        desired_method = method.method
    method.currency = currency
    method.method = desired_method
    # The version guard reads the method row, so the row must carry the new
    # method/rail pairing before its new version is inserted.
    method.save(update_fields=["currency", "method"])
    # A disabled method is a preference only, not a destination snapshot, so
    # only an enabled one records a version.
    new_version = False
    if enabled:
        current = method.current_version if method.current_version_id else None
        if current is None:
            new_version = True
        elif currency == "EUR" and (
            current.country != desired_country
            or current.rail != _rail_for(method)
        ):
            new_version = True
        if new_version:
            method.current_version = _version(
                method, actor=actor, country=desired_country
            )
            if currency == "EUR":
                method.status = "setup_required"
    method.enabled = enabled
    method.revision += 1
    # Preference changes must not erase the destination's review/readiness.
    # The API projects disabled separately when enabled is false.
    method.save(
        update_fields=[
            "currency",
            "enabled",
            "revision",
            "status",
            "current_version",
            "updated_at",
        ]
    )
    record_admin_action(
        actor=actor,
        action="payout_method.enabled" if enabled else "payout_method.disabled",
        target=method,
        after={"currency": currency, "revision": method.revision},
    )
    return method


@sensitive_variables()
@transaction.atomic
def submit_dzd_profile(
    *,
    actor,
    expected_revision,
    first_name,
    last_name,
    ccp_number,
    ccp_key,
    rip,
    proof_reference,
    consent_policy=POLICY_VERSION,
):
    if (
        consent_policy != POLICY_VERSION
        or not isinstance(first_name, str)
        or not isinstance(last_name, str)
        or not first_name.strip()
        or not last_name.strip()
        or max(len(first_name), len(last_name)) > 160
    ):
        raise ValidationError("Profile names and current consent are required.")
    method = _method(actor, "DZD", expected_revision)
    proof = (
        PayoutEvidence.objects.select_for_update(no_key=True)
        .filter(
            public_reference=proof_reference,
            owner=actor,
            purpose="account_document",
            upload_state="complete",
            logical_store="payout",
        )
        .first()
    )
    if not proof or DzdPayoutProfileRevision.objects.filter(evidence=proof).exists():
        raise ValidationError("A new owned full crossed cheque image is required.")
    require_available_evidence(proof)
    method.currency = "DZD"
    method.save(update_fields=["currency"])
    number, key, rip = postal_account(ccp_number=ccp_number, ccp_key=ccp_key, rip=rip)
    fingerprint = account_fingerprint(number, key, rip)
    ccp_mask, rip_mask = postal_account_masks(number, rip)
    sequence = (
        method.dzd_revisions.order_by("-sequence")
        .values_list("sequence", flat=True)
        .first()
        or 0
    ) + 1
    profile = DzdPayoutProfileRevision(
        method=method,
        sequence=sequence,
        ccp_last_four=ccp_mask,
        rip_last_four=rip_mask,
        account_fingerprint=fingerprint,
        evidence=proof,
    )
    for field, value in {
        "first_name": first_name,
        "last_name": last_name,
        "ccp_number": number,
        "ccp_key": key,
        "rip": rip,
    }.items():
        setattr(
            profile,
            field + "_encrypted",
            encrypt(
                value,
                model="DzdPayoutProfileRevision",
                record=profile.public_reference,
                field=field,
            ),
        )
    profile.save()
    record_admin_action(
        actor=actor,
        action="payout_profile.proof_attached",
        target=profile,
        after={"evidence": str(proof.public_reference)},
    )
    method.current_version = _version(
        method, actor=actor, country="DZ", profile=profile
    )
    method.revision += 1
    method.status = "pending_review"
    # Duplicate accounts never disclose the other traveler or auto-reject.
    duplicate = (
        DzdPayoutProfileRevision.objects.filter(account_fingerprint=fingerprint)
        .exclude(method__traveler=actor)
        .exists()
    )
    method.status_reason = (
        "cross_user_account_review" if duplicate else "profile_review_required"
    )
    method.save(
        update_fields=[
            "currency",
            "current_version",
            "revision",
            "status",
            "status_reason",
            "updated_at",
        ]
    )
    record_admin_action(
        actor=actor,
        action="payout_profile.submitted",
        target=profile,
        after={"sequence": sequence},
    )
    record_admin_action(
        actor=actor,
        action="payout_method.destination_versioned",
        target=method,
        after={"revision": method.revision},
    )
    return method


@sensitive_variables()
@transaction.atomic
def submit_eur_manual_profile(
    *,
    actor,
    expected_revision,
    first_name,
    last_name,
    bank_country,
    iban,
    bic,
    bank_name,
    proof_reference,
    consent_policy=POLICY_VERSION,
):
    if (
        consent_policy != POLICY_VERSION
        or not isinstance(first_name, str)
        or not isinstance(last_name, str)
        or not first_name.strip()
        or not last_name.strip()
        or max(len(first_name), len(last_name)) > 160
    ):
        raise ValidationError("Profile names and current consent are required.")
    if (
        not isinstance(bank_name, str)
        or not bank_name.strip()
        or len(bank_name.strip()) > 160
    ):
        raise ValidationError({"bank_name": "Enter the bank name."})
    if not manual_eur_enabled():
        raise ManualEurPayoutsDisabled("Manual euro payouts are disabled.")
    details = validate_manual_eur_bank(bank_country=bank_country, iban=iban, bic=bic)
    method = _method(actor, "EUR", expected_revision)
    version = method.current_version if method.current_version_id else None
    if (
        method.method != "manual"
        or version is None
        or version.rail != "manual"
        or version.currency != "EUR"
        or version.country != details["bank_country"]
    ):
        raise ValidationError(
            "Choose this manual euro bank country as your payout preference first."
        )
    proof = (
        PayoutEvidence.objects.select_for_update(no_key=True)
        .filter(
            public_reference=proof_reference,
            owner=actor,
            purpose="account_document",
            upload_state="complete",
            logical_store="payout",
        )
        .first()
    )
    if not proof or DzdPayoutProfileRevision.objects.filter(evidence=proof).exists():
        raise ValidationError("A new owned bank document is required.")
    require_available_evidence(proof)
    method.currency = "EUR"
    method.save(update_fields=["currency"])
    fingerprint = manual_eur_account_fingerprint(
        details["bank_country"], details["iban"]
    )
    sequence = (
        method.dzd_revisions.order_by("-sequence")
        .values_list("sequence", flat=True)
        .first()
        or 0
    ) + 1
    profile = DzdPayoutProfileRevision(
        method=method,
        sequence=sequence,
        currency="EUR",
        bank_country=details["bank_country"],
        iban_last_four=details["iban_last_four"],
        ccp_last_four="",
        rip_last_four="",
        account_fingerprint=fingerprint,
        evidence=proof,
    )
    for field, value in {
        "first_name": first_name,
        "last_name": last_name,
        "iban": details["iban"],
        "bic": details["bic"],
        "bank_name": bank_name.strip(),
    }.items():
        setattr(
            profile,
            field + "_encrypted",
            encrypt(
                value,
                model="DzdPayoutProfileRevision",
                record=profile.public_reference,
                field=field,
            ),
        )
    profile.save()
    record_admin_action(
        actor=actor,
        action="payout_profile.proof_attached",
        target=profile,
        after={"evidence": str(proof.public_reference)},
    )
    method.current_version = _version(
        method,
        actor=actor,
        country=details["bank_country"],
        profile=profile,
    )
    method.revision += 1
    method.status = "pending_review"
    # Duplicate accounts never disclose the other traveler or auto-reject.
    duplicate = (
        DzdPayoutProfileRevision.objects.filter(account_fingerprint=fingerprint)
        .exclude(method__traveler=actor)
        .exists()
    )
    method.status_reason = (
        "cross_user_account_review" if duplicate else "profile_review_required"
    )
    method.save(
        update_fields=[
            "currency",
            "current_version",
            "revision",
            "status",
            "status_reason",
            "updated_at",
        ]
    )
    record_admin_action(
        actor=actor,
        action="payout_profile.submitted",
        target=profile,
        after={"sequence": sequence},
    )
    record_admin_action(
        actor=actor,
        action="payout_method.destination_versioned",
        target=method,
        after={"revision": method.revision},
    )
    return method


@transaction.atomic
def assign_identity_review(*, actor, traveler_id, reviewer_id):
    require_capabilities(actor, "review_payout_profiles", "view_payout_sensitive")
    reviewer = User.objects.get(pk=reviewer_id)
    if not has_all_admin_permissions(reviewer, "attest_payout_identity"):
        raise PermissionDenied("Identity reviewer capability required.")
    kyc = (
        KycSubmission.objects.filter(user_id=traveler_id, status="approved")
        .order_by("-reviewed_at", "-pk")
        .first()
    )
    if not kyc or (kyc.expires_at and kyc.expires_at <= timezone.now()):
        raise ValidationError("Approved KYC required.")
    assignment = PayoutIdentityReviewAssignment.objects.create(
        traveler_id=traveler_id,
        reviewer=reviewer,
        kyc_submission=kyc,
        assigned_by=actor,
    )
    record_admin_action(
        actor=actor, action="payout_identity.assigned", target=assignment
    )
    return assignment


@sensitive_variables()
@transaction.atomic
def attest_identity(
    *, actor, assignment_reference, given_name, family_name, aliases=()
):
    require_capabilities(actor, "attest_payout_identity")
    assignment = PayoutIdentityReviewAssignment.objects.get(
        public_reference=assignment_reference, reviewer=actor, closed_at__isnull=True
    )
    # KYC witness precedes payout identity/profile records in canonical order.
    kyc = KycSubmission.objects.select_for_update(no_key=True).get(
        pk=assignment.kyc_submission_id
    )
    assignment = PayoutIdentityReviewAssignment.objects.select_for_update(
        no_key=True
    ).get(pk=assignment.pk)
    if (
        assignment.closed_at
        or kyc.status != "approved"
        or (kyc.expires_at and kyc.expires_at <= timezone.now())
    ):
        raise ValidationError("Current approved KYC and open assignment required.")
    if (
        not given_name.strip()
        or not family_name.strip()
        or max(len(given_name), len(family_name)) > 160
    ):
        raise ValidationError("Legal given and family names required.")
    if (
        not isinstance(aliases, (list, tuple))
        or len(aliases) > 10
        or any(
            not isinstance(a, (list, tuple))
            or len(a) != 2
            or any(not isinstance(v, str) or not v.strip() or len(v) > 160 for v in a)
            for a in aliases
        )
    ):
        raise ValidationError("Invalid attested aliases.")
    previous = (
        PayoutIdentityAttestation.objects.filter(traveler=assignment.traveler)
        .order_by("-attested_at", "-pk")
        .first()
    )
    record = PayoutIdentityAttestation(
        traveler=assignment.traveler,
        kyc_submission=kyc,
        attested_by=actor,
        policy_version=POLICY_VERSION,
        supersedes=previous,
    )
    for field, value in {
        "given_name": given_name,
        "family_name": family_name,
        "aliases": json.dumps(aliases),
    }.items():
        setattr(
            record,
            field + "_encrypted",
            encrypt(
                value,
                model="PayoutIdentityAttestation",
                record=record.public_reference,
                field=field,
            ),
        )
    record.save()
    assignment.closed_at = timezone.now()
    assignment.save(update_fields=["closed_at"])
    record_admin_action(
        actor=actor,
        action="payout_identity.attested",
        target=record,
        after={"policy_version": POLICY_VERSION},
    )
    return record


@transaction.atomic
def revoke_identity(*, actor, attestation_reference, reason_code):
    require_capabilities(actor, "attest_payout_identity")
    record = PayoutIdentityAttestation.objects.get(
        public_reference=attestation_reference
    )
    if record.attested_by_id != actor.pk or not reason_code:
        raise PermissionDenied("Only the attesting reviewer can revoke this authority.")
    revocation, created = PayoutIdentityRevocation.objects.get_or_create(
        attestation=record, defaults={"actor": actor, "reason_code": reason_code}
    )
    if created:
        record_admin_action(
            actor=actor, action="payout_identity.revoked", target=revocation
        )
    return revocation


@sensitive_variables()
def profile_name_consistency(*, actor, profile):
    require_capabilities(actor, "review_payout_profiles", "view_payout_sensitive")
    attestation = (
        PayoutIdentityAttestation.objects.filter(
            traveler_id=profile.method.traveler_id,
            revocation__isnull=True,
            successors__isnull=True,
            kyc_submission__status="approved",
        )
        .select_related("kyc_submission")
        .order_by("-attested_at", "-pk")
        .first()
    )
    from .payout_identity import compare_names

    if not attestation or (
        attestation.kyc_submission.expires_at
        and attestation.kyc_submission.expires_at <= timezone.now()
    ):
        return compare_names("", "")
    given = decrypt(
        profile.first_name_encrypted,
        model="DzdPayoutProfileRevision",
        record=profile.public_reference,
        field="first_name",
    )
    family = decrypt(
        profile.last_name_encrypted,
        model="DzdPayoutProfileRevision",
        record=profile.public_reference,
        field="last_name",
    )
    verified_given = decrypt(
        attestation.given_name_encrypted,
        model="PayoutIdentityAttestation",
        record=attestation.public_reference,
        field="given_name",
    )
    verified_family = decrypt(
        attestation.family_name_encrypted,
        model="PayoutIdentityAttestation",
        record=attestation.public_reference,
        field="family_name",
    )
    aliases = json.loads(
        decrypt(
            attestation.aliases_encrypted,
            model="PayoutIdentityAttestation",
            record=attestation.public_reference,
            field="aliases",
        )
    )
    result = compare_names(
        given,
        family,
        attested_given=verified_given,
        attested_family=verified_family,
        aliases=aliases,
    )
    record_admin_action(
        actor=actor,
        action="payout_identity.compared",
        target=profile,
        after={"classification": result["classification"]},
    )
    return result
