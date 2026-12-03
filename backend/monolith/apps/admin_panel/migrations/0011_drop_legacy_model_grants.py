# S1: member routes no longer read Django model permissions.
#
# Staff powers are decided only by the console's own capability matrix
# (``admin_panel.*`` codes on role groups). The Phase 4 model-level grants that
# member routes used to check are dead, and a direct per-user grant is never a
# staff authority, so both are removed here.

from django.db import migrations
from django.db.models import Q

#: (app_label, codename) of the retired Phase 4 model permissions.
LEGACY_PERMISSIONS = (
    ("disputes", "view_dispute"),
    ("disputes", "view_dispute_evidence"),
    ("disputes", "resolve_dispute"),
    ("deals", "record_no_show"),
    ("finance", "settle_payout"),
)


def drop_legacy_model_grants(apps, schema_editor):
    alias = schema_editor.connection.alias
    Permission = apps.get_model("auth", "Permission")
    Group = apps.get_model("auth", "Group")
    User = apps.get_model("accounts", "User")

    pairs = Q()
    for app_label, codename in LEGACY_PERMISSIONS:
        pairs |= Q(content_type__app_label=app_label, codename=codename)
    permission_ids = (
        Permission.objects.using(alias)
        .filter(pairs)
        .values_list("pk", flat=True)
    )
    Group.permissions.through.objects.using(alias).filter(
        permission_id__in=list(permission_ids)
    ).delete()
    User.user_permissions.through.objects.using(alias).all().delete()


class Migration(migrations.Migration):
    dependencies = [
        ("admin_panel", "0010_p3a_profile_photos"),
        ("auth", "0012_alter_user_first_name_max_length"),
    ]

    operations = [
        migrations.RunPython(
            drop_legacy_model_grants,
            migrations.RunPython.noop,
        ),
    ]
