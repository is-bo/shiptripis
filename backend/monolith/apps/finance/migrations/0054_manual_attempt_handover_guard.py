"""Allow audited operator handover on live manual payout attempts.

A manual payout attempt can be handed over to another Finance operator while it
is prepared, dispatch_committed or sent. `committed_at` remains immutable once
set, and `operator_id` may only change alongside the matching
`manual_attempt_handed_over` event at the payout's current state version.
"""

from django.db import migrations

NEW_GUARD = """
    CREATE OR REPLACE FUNCTION finance_manual_receipt_guard() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN
      IF TG_TABLE_NAME = 'finance_manual_payout_receipt' THEN
        IF NOT EXISTS (SELECT 1 FROM finance_payout_attempt a JOIN finance_payout_evidence e
          ON e.id=NEW.evidence_id WHERE a.id=NEW.attempt_id AND a.rail='manual'
          AND a.status IN ('dispatch_committed','sent') AND a.committed_at IS NOT NULL
          AND a.operator_id=NEW.operator_id AND e.owner_id=NEW.operator_id
          AND e.purpose='transfer_receipt' AND e.upload_state='complete'
          AND e.digest<>'' AND e.object_key<>'')
          THEN RAISE EXCEPTION 'Manual receipt contract mismatch'; END IF;
      ELSIF TG_TABLE_NAME = 'finance_payout' THEN
        IF NEW.snapshot_version>0 AND NEW.method='manual' AND NEW.status IN ('sent','paid') THEN
          IF NEW.sent_at IS NULL OR NOT EXISTS (
            SELECT 1 FROM finance_payout_attempt a JOIN finance_manual_payout_receipt r
              ON r.attempt_id=a.id WHERE a.payout_id=NEW.id
              AND a.instruction_version_id=NEW.active_instruction_version_id
              AND a.amount_eur_cents=NEW.amount_eur_cents AND a.committed_at IS NOT NULL
              AND (NEW.status='sent' OR r.completed_attested))
            THEN RAISE EXCEPTION 'Manual settlement requires committed receipt evidence'; END IF;
        END IF;
      ELSIF TG_TABLE_NAME = 'finance_payout_attempt' THEN
        IF OLD.rail='manual' AND OLD.committed_at IS NOT NULL
          AND NEW.committed_at IS DISTINCT FROM OLD.committed_at
          THEN RAISE EXCEPTION 'Manual operator commitment is immutable'; END IF;
        IF OLD.rail='manual' AND NEW.operator_id IS DISTINCT FROM OLD.operator_id THEN
          IF OLD.status NOT IN ('prepared','dispatch_committed','sent')
            OR NEW.status <> OLD.status
            OR NEW.operator_id IS NULL
            OR NOT EXISTS (
              SELECT 1 FROM finance_payout p JOIN finance_payout_event e
                ON e.payout_id=p.id AND e.sequence=p.state_version
                WHERE p.id=NEW.payout_id
                AND e.reason_code='manual_attempt_handed_over'
                AND e.actor_id=NEW.operator_id
                AND e.previous_state=p.status
                AND e.new_state=p.status)
            THEN RAISE EXCEPTION 'Manual operator commitment is immutable'; END IF;
        END IF;
      END IF;
      RETURN NEW;
    END; $$;"""

OLD_GUARD = """
    CREATE OR REPLACE FUNCTION finance_manual_receipt_guard() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN
      IF TG_TABLE_NAME = 'finance_manual_payout_receipt' THEN
        IF NOT EXISTS (SELECT 1 FROM finance_payout_attempt a JOIN finance_payout_evidence e
          ON e.id=NEW.evidence_id WHERE a.id=NEW.attempt_id AND a.rail='manual'
          AND a.status IN ('dispatch_committed','sent') AND a.committed_at IS NOT NULL
          AND a.operator_id=NEW.operator_id AND e.owner_id=NEW.operator_id
          AND e.purpose='transfer_receipt' AND e.upload_state='complete'
          AND e.digest<>'' AND e.object_key<>'')
          THEN RAISE EXCEPTION 'Manual receipt contract mismatch'; END IF;
      ELSIF TG_TABLE_NAME = 'finance_payout' THEN
        IF NEW.snapshot_version>0 AND NEW.method='manual' AND NEW.status IN ('sent','paid') THEN
          IF NEW.sent_at IS NULL OR NOT EXISTS (
            SELECT 1 FROM finance_payout_attempt a JOIN finance_manual_payout_receipt r
              ON r.attempt_id=a.id WHERE a.payout_id=NEW.id
              AND a.instruction_version_id=NEW.active_instruction_version_id
              AND a.amount_eur_cents=NEW.amount_eur_cents AND a.committed_at IS NOT NULL
              AND (NEW.status='sent' OR r.completed_attested))
            THEN RAISE EXCEPTION 'Manual settlement requires committed receipt evidence'; END IF;
        END IF;
      ELSIF TG_TABLE_NAME = 'finance_payout_attempt' THEN
        IF OLD.rail='manual' AND ROW(NEW.operator_id, NEW.committed_at)
          IS DISTINCT FROM ROW(OLD.operator_id, OLD.committed_at)
          AND (NEW.operator_id IS DISTINCT FROM OLD.operator_id OR OLD.committed_at IS NOT NULL)
          THEN RAISE EXCEPTION 'Manual operator commitment is immutable'; END IF;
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
    works_with_previous_release = True
    dependencies = [("finance", "0053_finance_hold_provider_amount")]
    operations = [migrations.RunPython(install, uninstall)]
