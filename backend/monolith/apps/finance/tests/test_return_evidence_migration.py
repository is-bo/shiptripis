"""Exercise the forward data step and its actual check on an isolated table."""

from importlib import import_module

from django.db import IntegrityError, connection, migrations, models, transaction
from django.test import TestCase
from django.test.utils import isolate_apps


class ReturnEvidenceMigrationTests(TestCase):
    @isolate_apps("apps.finance")
    def test_old_return_keeps_the_decision_without_inventing_evidence(self):
        migration = import_module("apps.finance.migrations.0041_refund_amount_and_return_evidence")

        class PaymentAttempt(models.Model):
            provider_amount_minor = models.PositiveBigIntegerField()
            operational_resolution = models.CharField(max_length=16)
            operational_resolution_reason = models.CharField(max_length=500)
            operational_return_reference = models.CharField(max_length=128, default="")
            operational_returned_amount_minor = models.PositiveBigIntegerField(null=True)

            class Meta:
                app_label = "finance"
                db_table = "review_0041_attempt"

        # Only the columns that the forward migration reads. TestCase rolls
        # back the fixture table together with its rows.
        with connection.schema_editor() as editor:
            editor.create_model(PaymentAttempt)
            for decision in ("returned", "no_debit"):
                PaymentAttempt.objects.create(
                    provider_amount_minor=987,
                    operational_resolution=decision,
                    operational_resolution_reason="Original staff record",
                )
            for step in migration.Migration.operations:
                if isinstance(step, migrations.RunPython) and step.code is migration.preserve_legacy_decisions:
                    step.code(PaymentAttempt._meta.apps, editor)
                if isinstance(step, migrations.AddConstraint) and step.model_name == "paymentattempt":
                    editor.add_constraint(PaymentAttempt, step.constraint)

        old = PaymentAttempt.objects.get(operational_resolution="resolved")
        assert old.operational_resolution_reason == "Original staff record"
        assert old.provider_amount_minor == 987
        assert old.operational_return_reference == ""
        assert old.operational_returned_amount_minor is None
        assert PaymentAttempt.objects.filter(operational_resolution="no_debit").exists()
        with self.assertRaises(IntegrityError), transaction.atomic():
            PaymentAttempt.objects.filter(pk=old.pk).update(operational_resolution="returned")
