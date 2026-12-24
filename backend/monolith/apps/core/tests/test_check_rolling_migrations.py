"""A rolling deploy is refused when the running release could fail on the schema."""

from io import StringIO
from unittest.mock import patch

from django.core.management import CommandError, call_command
from django.db import migrations, models
from django.db.migrations.executor import MigrationExecutor
from django.db.models.functions import Now
from django.test import TestCase

COMMAND = "apps.core.management.commands.check_rolling_migrations"


class CheckRollingMigrationsTests(TestCase):
    def check(self, *operations, app="parcels", **attributes) -> str:
        """The refusal's text, or "" when the plan may run beside the old release."""

        migration = type(
            "Migration",
            (migrations.Migration,),
            {"operations": list(operations), **attributes},
        )("9999_next", app)
        # The first plan is this test's; the command asks for its applied
        # state with the second one, the real full plan.
        real = MigrationExecutor.migration_plan
        plans = iter([[(migration, False)]])

        def plan(executor, targets, clean_start=False):
            return next(plans, None) or real(executor, targets, clean_start)

        with patch.object(MigrationExecutor, "migration_plan", plan):
            try:
                call_command("check_rolling_migrations", stdout=StringIO())
            except CommandError as error:
                return str(error)
        return ""

    def test_nothing_pending_passes(self):
        out = StringIO()
        call_command("check_rolling_migrations", stdout=out)
        self.assertIn("0 pending", out.getvalue())

    def test_additions_the_old_release_can_ignore_pass(self):
        name = "parcelrequest"
        for operation in (
            migrations.AddField(name, "a", models.TextField(null=True)),
            migrations.AddField(name, "b", models.TextField(db_default="")),
            migrations.AddField(name, "c", models.TextField(db_default=models.Value(""))),
            migrations.AddField(
                name, "d", models.ForeignKey("accounts.User", models.CASCADE, null=True)
            ),
            migrations.AddField(name, "e", models.ManyToManyField("accounts.User")),
            migrations.AddField(name, "f", models.PositiveIntegerField(db_default=0)),
            migrations.AddField(name, "g", models.TextField(null=True, unique=True)),
            migrations.AddIndex(name, models.Index(fields=["id"], name="rolling_ix")),
            migrations.AlterModelOptions(name, {"ordering": ["id"]}),
        ):
            with self.subTest(operation=operation.describe()):
                self.assertEqual(self.check(operation), "")

    def test_what_the_old_release_would_fail_on_is_refused(self):
        name = "parcelrequest"
        for operation in (
            migrations.AddField(name, "a", models.TextField(default="")),
            migrations.AddField(name, "b", models.DateTimeField(db_default=Now())),
            migrations.AddField(name, "c", models.TextField(db_default="", unique=True)),
            migrations.RemoveField(name, "status"),
            migrations.RenameField(name, "status", "state"),
            migrations.AlterField(name, "status", models.IntegerField()),
            migrations.RenameModel(name, "Other"),
            migrations.DeleteModel(name),
            migrations.AddConstraint(
                name, models.CheckConstraint(condition=models.Q(id__gt=0), name="r_ck")
            ),
            migrations.RunPython(migrations.RunPython.noop),
            migrations.RunSQL("SELECT 1"),
        ):
            with self.subTest(operation=operation.describe()):
                self.assertIn("application stopped", self.check(operation))

    def test_a_change_without_sql_passes(self):
        from apps.parcels.models import ParcelRequest

        field = ParcelRequest._meta.get_field("status").clone()
        field.help_text = "only Python reads this"
        self.assertEqual(
            self.check(migrations.AlterField("parcelrequest", "status", field)), ""
        )

    def test_a_reviewed_migration_passes(self):
        self.assertEqual(
            self.check(
                migrations.RunPython(migrations.RunPython.noop),
                works_with_previous_release=True,
            ),
            "",
        )

    def test_a_table_created_by_the_same_deploy_is_free(self):
        self.assertEqual(
            self.check(
                migrations.CreateModel(
                    "Fresh", [("id", models.BigAutoField(primary_key=True))]
                ),
                migrations.AddField("fresh", "size", models.IntegerField(default=0)),
                migrations.AddConstraint(
                    "fresh",
                    models.CheckConstraint(condition=models.Q(id__gt=0), name="f_ck"),
                ),
            ),
            "",
        )

    def test_what_reads_every_row_of_a_large_table_is_refused(self):
        with patch(f"{COMMAND}._rows", return_value=100_001):
            self.assertEqual(
                self.check(
                    migrations.AddField(
                        "parcelrequest", "note", models.TextField(db_default="")
                    )
                ),
                "",
            )
            for operation in (
                migrations.AddIndex(
                    "parcelrequest", models.Index(fields=["id"], name="big_ix")
                ),
                migrations.AddField(
                    "parcelrequest", "count", models.PositiveIntegerField(null=True)
                ),
                migrations.AddField(
                    "parcelrequest",
                    "user",
                    models.ForeignKey(
                        "accounts.User", models.CASCADE, null=True, db_index=False
                    ),
                ),
                migrations.AddField(
                    "parcelrequest",
                    "code",
                    models.CharField(max_length=9, null=True, unique=True),
                ),
            ):
                with self.subTest(operation=operation.describe()):
                    self.assertIn("too large", self.check(operation))
