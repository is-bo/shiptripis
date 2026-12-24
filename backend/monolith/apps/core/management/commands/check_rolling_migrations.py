"""Refuse a rolling deploy whose pending migrations break the running release.

During `vps deploy` the previous release keeps serving on the new schema, so a
pending migration may only add what that release can ignore. A migration this
command cannot judge says so itself, once a review has shown that the previous
release keeps working on the new schema, that the new release accepts the rows
the previous one still writes after it, and that no step locks a busy table:

    class Migration(migrations.Migration):
        works_with_previous_release = True
"""

from __future__ import annotations

from django.core.management.base import BaseCommand, CommandError
from django.db import connection, migrations, models
from django.db.migrations.executor import MigrationExecutor
from django.db.models.fields import NOT_PROVIDED

#: Building an index or checking a constraint stops every write to the table: a
#: moment on a table this size.
SMALL_TABLE_ROWS = 100_000


def _rows(table: str) -> int:
    """The planner's estimate; a table never analysed (-1) or not there yet is 0."""

    with connection.cursor() as cursor:
        cursor.execute(
            "SELECT reltuples FROM pg_class WHERE oid = to_regclass(%s)",
            [connection.ops.quote_name(table)],
        )
        row = cursor.fetchone()
    return max(0, int(row[0])) if row else 0


def _problem(app_label, operation, before, after, created) -> str | None:
    """Why the previous release may fail on `operation`, or None."""

    if isinstance(operation, migrations.CreateModel):
        created.add((app_label, operation.name_lower))
        return None
    # Nobody uses a table this same deploy creates.
    model_name = getattr(operation, "model_name_lower", None) or getattr(
        operation, "name_lower", None
    )
    if (app_label, model_name) in created:
        return None

    def size_problem() -> str | None:
        table = before.apps.get_model(app_label, model_name)._meta.db_table
        if _rows(table) > SMALL_TABLE_ROWS:
            return f"builds an index or checks a constraint on {table}, which is too large to block"
        return None

    if isinstance(
        operation,
        (
            migrations.AlterModelOptions,
            migrations.AlterModelManagers,
            migrations.RemoveIndex,
        ),
    ):
        return None
    if isinstance(operation, migrations.AddIndex):
        return size_problem()
    if isinstance(operation, migrations.AddField):
        # The model's copy: `db_check` needs the column's name.
        model = after.apps.get_model(app_label, model_name)
        field = model._meta.get_field(operation.name)
        if isinstance(field, models.ManyToManyField):
            return None
        if not field.null and field.db_default is NOT_PROVIDED:
            return "adds a required column: the previous release cannot fill it"
        if isinstance(field, models.GeneratedField) or (
            hasattr(field.db_default, "resolve_expression")
            and not isinstance(field.db_default, models.Value)
        ):
            return "computes a value for every row, which locks the table"
        if field.unique and field.db_default is not NOT_PROVIDED:
            return "gives every row the previous release adds the same unique value"
        reads_every_row = (
            field.db_index
            or field.unique
            or field.db_check(connection)
            or (field.remote_field and field.db_constraint)
        )
        return size_problem() if reads_every_row else None
    if isinstance(operation, migrations.AlterField):
        with connection.schema_editor(collect_sql=True, atomic=False) as editor:
            operation.database_forwards(app_label, editor, before, after)
        if not any(not line.startswith("--") for line in editor.collected_sql):
            return None
    return "is not known to be safe"


class Command(BaseCommand):
    help = "Fail unless every pending migration works with the running release."

    def handle(self, *args, **options):
        executor = MigrationExecutor(connection)
        plan = executor.migration_plan(executor.loader.graph.leaf_nodes())
        state = executor._create_project_state(with_applied_migrations=True)
        created: set[tuple[str, str]] = set()
        problems = []
        for migration, _backwards in plan:
            reviewed = getattr(migration, "works_with_previous_release", False)
            for operation in migration.operations:
                before = state.clone()
                operation.state_forwards(migration.app_label, state)
                problem = _problem(
                    migration.app_label, operation, before, state, created
                )
                if problem and not reviewed:
                    problems.append(
                        f"{migration}: {operation.describe()}: {problem}"
                    )
        if problems:
            raise CommandError(
                "These migrations need the application stopped:\n"
                + "\n".join(problems)
            )
        self.stdout.write(f"{len(plan)} pending migrations work with the running release")
