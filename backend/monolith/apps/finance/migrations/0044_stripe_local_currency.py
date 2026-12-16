"""Stripe bank payouts in pounds, US dollars and Canadian dollars.

Transfers still leave the platform in euros and every allocation stays in euro
cents. A disbursement from a UK, US or Canadian connected account is in that
account's currency, for what Stripe converted the euros into, so its allocations
are euro payouts and its amount is not comparable to their euro sum; a euro
disbursement keeps the bound that its allocations never exceed it.
"""

from django.db import migrations, models

NEW_GUARD = """
    CREATE OR REPLACE FUNCTION finance_payout_execution_guard() RETURNS trigger
    LANGUAGE plpgsql AS $$
    DECLARE allocated bigint;
    BEGIN
      IF TG_TABLE_NAME = 'finance_payout_provider_operation' THEN
        IF TG_OP = 'UPDATE' AND ROW(NEW.funding_allocation_id, NEW.disbursement_id)
          IS DISTINCT FROM ROW(OLD.funding_allocation_id, OLD.disbursement_id)
          THEN RAISE EXCEPTION 'Provider operation execution link is immutable'; END IF;
        IF NEW.funding_allocation_id IS NOT NULL AND NEW.kind <> 'transfer_create'
          THEN RAISE EXCEPTION 'Only a transfer executes a funding allocation'; END IF;
        IF NEW.disbursement_id IS NOT NULL
          AND NEW.kind NOT IN ('bank_payout_create', 'bank_payout_cancel')
          THEN RAISE EXCEPTION 'Only a bank payout operation owns a disbursement'; END IF;
        IF NEW.funding_allocation_id IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM finance_payout_funding_allocation a
            WHERE a.id = NEW.funding_allocation_id
              AND a.attempt_id = NEW.attempt_id
              AND a.provider_mode = NEW.provider_mode
              AND a.amount_eur_cents = NEW.amount_minor)
          THEN RAISE EXCEPTION 'Transfer does not match its funding allocation'; END IF;
        IF NEW.disbursement_id IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM finance_stripe_disbursement d
            WHERE d.id = NEW.disbursement_id AND d.provider_mode = NEW.provider_mode)
          THEN RAISE EXCEPTION 'Bank payout operation mode mismatch'; END IF;

      ELSIF TG_TABLE_NAME = 'finance_stripe_disbursement' THEN
        IF TG_OP = 'UPDATE' AND ROW(NEW.account_id, NEW.provider_mode, NEW.currency,
             NEW.amount_minor, NEW.method, NEW.public_reference)
          IS DISTINCT FROM ROW(OLD.account_id, OLD.provider_mode, OLD.currency,
             OLD.amount_minor, OLD.method, OLD.public_reference)
          THEN RAISE EXCEPTION 'Disbursement identity is immutable'; END IF;
        IF TG_OP = 'UPDATE' AND OLD.provider_payout_id <> ''
          AND NEW.provider_payout_id <> OLD.provider_payout_id
          THEN RAISE EXCEPTION 'Disbursement provider identity is immutable'; END IF;
        IF NOT EXISTS (SELECT 1 FROM finance_stripe_payout_account a
             WHERE a.id = NEW.account_id AND a.provider_mode = NEW.provider_mode)
          THEN RAISE EXCEPTION 'Disbursement account mode mismatch'; END IF;

      ELSIF TG_TABLE_NAME = 'finance_stripe_disbursement_allocation' THEN
        IF TG_OP = 'UPDATE' AND ROW(NEW.disbursement_id, NEW.payout_id, NEW.attempt_id,
             NEW.amount_eur_cents)
          IS DISTINCT FROM ROW(OLD.disbursement_id, OLD.payout_id, OLD.attempt_id,
             OLD.amount_eur_cents)
          THEN RAISE EXCEPTION 'Disbursement allocation is immutable'; END IF;
        IF NOT EXISTS (SELECT 1 FROM finance_payout p
             JOIN finance_stripe_disbursement d ON d.id = NEW.disbursement_id
             WHERE p.id = NEW.payout_id AND p.provider_mode = d.provider_mode
               AND (p.payout_currency = d.currency
                    OR (p.payout_currency = 'EUR' AND d.currency IN ('GBP', 'USD', 'CAD'))))
          THEN RAISE EXCEPTION 'Disbursement allocation contract mismatch'; END IF;
        SELECT COALESCE(SUM(amount_eur_cents), 0) INTO allocated
          FROM finance_stripe_disbursement_allocation
          WHERE disbursement_id = NEW.disbursement_id AND id <> NEW.id;
        IF allocated + NEW.amount_eur_cents > (
             SELECT amount_minor FROM finance_stripe_disbursement
             WHERE id = NEW.disbursement_id AND currency = 'EUR')
          THEN RAISE EXCEPTION 'Allocations exceed the bank payout amount'; END IF;
      END IF;
      RETURN NEW;
    END; $$;"""

OLD_GUARD = """
    CREATE OR REPLACE FUNCTION finance_payout_execution_guard() RETURNS trigger
    LANGUAGE plpgsql AS $$
    DECLARE allocated bigint;
    BEGIN
      IF TG_TABLE_NAME = 'finance_payout_provider_operation' THEN
        IF TG_OP = 'UPDATE' AND ROW(NEW.funding_allocation_id, NEW.disbursement_id)
          IS DISTINCT FROM ROW(OLD.funding_allocation_id, OLD.disbursement_id)
          THEN RAISE EXCEPTION 'Provider operation execution link is immutable'; END IF;
        IF NEW.funding_allocation_id IS NOT NULL AND NEW.kind <> 'transfer_create'
          THEN RAISE EXCEPTION 'Only a transfer executes a funding allocation'; END IF;
        IF NEW.disbursement_id IS NOT NULL
          AND NEW.kind NOT IN ('bank_payout_create', 'bank_payout_cancel')
          THEN RAISE EXCEPTION 'Only a bank payout operation owns a disbursement'; END IF;
        IF NEW.funding_allocation_id IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM finance_payout_funding_allocation a
            WHERE a.id = NEW.funding_allocation_id
              AND a.attempt_id = NEW.attempt_id
              AND a.provider_mode = NEW.provider_mode
              AND a.amount_eur_cents = NEW.amount_minor)
          THEN RAISE EXCEPTION 'Transfer does not match its funding allocation'; END IF;
        IF NEW.disbursement_id IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM finance_stripe_disbursement d
            WHERE d.id = NEW.disbursement_id AND d.provider_mode = NEW.provider_mode)
          THEN RAISE EXCEPTION 'Bank payout operation mode mismatch'; END IF;

      ELSIF TG_TABLE_NAME = 'finance_stripe_disbursement' THEN
        IF TG_OP = 'UPDATE' AND ROW(NEW.account_id, NEW.provider_mode, NEW.currency,
             NEW.amount_minor, NEW.method, NEW.public_reference)
          IS DISTINCT FROM ROW(OLD.account_id, OLD.provider_mode, OLD.currency,
             OLD.amount_minor, OLD.method, OLD.public_reference)
          THEN RAISE EXCEPTION 'Disbursement identity is immutable'; END IF;
        IF TG_OP = 'UPDATE' AND OLD.provider_payout_id <> ''
          AND NEW.provider_payout_id <> OLD.provider_payout_id
          THEN RAISE EXCEPTION 'Disbursement provider identity is immutable'; END IF;
        IF NOT EXISTS (SELECT 1 FROM finance_stripe_payout_account a
             WHERE a.id = NEW.account_id AND a.provider_mode = NEW.provider_mode)
          THEN RAISE EXCEPTION 'Disbursement account mode mismatch'; END IF;

      ELSIF TG_TABLE_NAME = 'finance_stripe_disbursement_allocation' THEN
        IF TG_OP = 'UPDATE' AND ROW(NEW.disbursement_id, NEW.payout_id, NEW.attempt_id,
             NEW.amount_eur_cents)
          IS DISTINCT FROM ROW(OLD.disbursement_id, OLD.payout_id, OLD.attempt_id,
             OLD.amount_eur_cents)
          THEN RAISE EXCEPTION 'Disbursement allocation is immutable'; END IF;
        IF NOT EXISTS (SELECT 1 FROM finance_payout p
             JOIN finance_stripe_disbursement d ON d.id = NEW.disbursement_id
             WHERE p.id = NEW.payout_id AND p.provider_mode = d.provider_mode
               AND p.payout_currency = d.currency)
          THEN RAISE EXCEPTION 'Disbursement allocation contract mismatch'; END IF;
        SELECT COALESCE(SUM(amount_eur_cents), 0) INTO allocated
          FROM finance_stripe_disbursement_allocation
          WHERE disbursement_id = NEW.disbursement_id AND id <> NEW.id;
        IF allocated + NEW.amount_eur_cents > (
             SELECT amount_minor FROM finance_stripe_disbursement
             WHERE id = NEW.disbursement_id)
          THEN RAISE EXCEPTION 'Allocations exceed the bank payout amount'; END IF;
      END IF;
      RETURN NEW;
    END; $$;"""


def install(apps, schema_editor):
    if schema_editor.connection.vendor == "postgresql":
        schema_editor.execute(NEW_GUARD)


def uninstall(apps, schema_editor):
    if schema_editor.connection.vendor == "postgresql":
        schema_editor.execute(OLD_GUARD)


class Migration(migrations.Migration):
    dependencies = [("finance", "0043_confirm_payout_destination")]

    operations = [
        migrations.RemoveConstraint(model_name="stripedisbursement", name="fin_disbursement_rail"),
        migrations.AddConstraint(
            model_name="stripedisbursement",
            constraint=models.CheckConstraint(
                condition=models.Q(
                    ("currency__in", ["EUR", "GBP", "USD", "CAD"]), ("method", "standard")
                ),
                name="fin_disbursement_rail",
            ),
        ),
        migrations.RunPython(install, uninstall),
    ]
