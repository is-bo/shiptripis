"""Account operations.

The booleans on the changelist are rendered as worded chips rather than the
default red/green icons, because on this model the icons lie by convention: a
red cross under IS BANNED means the account is *fine*, and a red cross under IS
KYC VERIFIED means it is not, and the two are drawn identically. The chips
carry the word and a tone that means the same thing in every column of the
admin.

There is no ban here (plan L16). Banning and restoring an account happen on the
person page of the operations console, with a required reason and an audit row
(`apps.admin_panel.staff_actions.set_account_ban`); this admin shows the flag
read only and says where to change it. Staff rights are read only the same way
(decision D5): the staff and Super Admin flags, the role groups and "active".

Nothing here adds or deletes an account or sets someone's password, and the
email and the "verified" flags are read only: the console does each of these
with a reason and an audit row, or the member does it. A change saves only the
fields the form changed, so a form opened before a password reset cannot write
the old hash or `session_epoch` back over it (N1, N-D).

Direct user permissions grant nothing (S5) and are shown read only; Django's
Group admin is not registered, because roles are the only source of a staff
capability.
"""

from django.contrib import admin
from django.contrib.admin.forms import AdminPasswordChangeForm as SiteOwnPasswordForm
from django.contrib.auth.admin import UserAdmin
from django.contrib.auth.models import Group
from django.db import transaction

from apps.core.admin_display import TONE_BAD, TONE_INFO, TONE_MUTE, TONE_OK, flag

from .models import OAuthIdentity, PasswordResetCode, User
from .sessions import write_password

# Importing `django.contrib.auth.admin` (above) registers Django's Group admin;
# roles are managed on the console staff page, so it must not be editable here.
admin.site.unregister(Group)


class _ReadOnlyAdmin(admin.ModelAdmin):
    """No add, no change, no delete: these rows are written by the server only."""

    def has_add_permission(self, request):  # noqa: ARG002
        return False

    def has_change_permission(self, request, obj=None):  # noqa: ARG002
        return False

    def has_delete_permission(self, request, obj=None):  # noqa: ARG002
        return False


class OwnPasswordForm(SiteOwnPasswordForm):
    """An operator's own password, changed with the old one
    (`apps.admin_panel.admin_site`), through the one password writer: every
    sign-in of the account ends and no other field of the row is written."""

    @transaction.atomic
    def set_password_and_save(self, user, password_field_name="password1", commit=True):
        from apps.admin_panel.models import AdminAuditLog
        from apps.admin_panel.two_step import end_password_access

        write_password(user, self.cleaned_data[password_field_name])
        AdminAuditLog.record(
            actor=user,
            action="admin.password_changed",
            target=user,
            reason="Own console password changed",
            metadata={"helper_keys_stopped": end_password_access(user)},
        )
        return user


@admin.register(User)
class ShipTripUserAdmin(UserAdmin):
    list_display = (
        "email",
        "full_name",
        "wilaya",
        "role",
        "phone_chip",
        "kyc_chip",
        "banned_chip",
        "staff_chip",
    )
    #: `True` is not the alarming value on every one of these — an unverified
    #: identity is what an operator should notice, and a banned account is.
    phone_chip = flag(
        "is_phone_verified", "Phone", true_tone=TONE_OK, false_tone=TONE_MUTE
    )
    kyc_chip = flag(
        "is_kyc_verified", "KYC", true_tone=TONE_OK, false_tone=TONE_MUTE
    )
    banned_chip = flag("is_banned", "Banned", true_tone=TONE_BAD, false_tone=TONE_MUTE)
    staff_chip = flag("is_staff", "Staff", true_tone=TONE_INFO, false_tone=TONE_MUTE)
    list_filter = (
        "role",
        "wilaya",
        "is_phone_verified",
        "is_kyc_verified",
        "is_banned",
        "is_staff",
    )
    search_fields = ("email", "phone", "full_name", "username")
    ordering = ("email",)
    fieldsets = (
        (None, {"fields": ("username",)}),
        *UserAdmin.fieldsets[1:],
        ("Wassla", {
            "fields": ("full_name", "phone", "wilaya", "role",
                       "is_phone_verified", "is_email_verified",
                       "is_kyc_verified", "ban_state", "staff_rights"),
        }),
    )
    readonly_fields = (
        "username",
        "email",
        "is_phone_verified",
        "is_email_verified",
        "is_kyc_verified",
        "ban_state",
        "staff_rights",
        "is_active",
        "is_staff",
        "is_superuser",
        "groups",
        "user_permissions",
    )

    def get_urls(self):
        # `UserAdmin` adds the page that sets someone's password.
        return super(UserAdmin, self).get_urls()

    def has_add_permission(self, request):  # noqa: ARG002
        return False

    def has_delete_permission(self, request, obj=None):  # noqa: ARG002
        return False

    def save_model(self, request, obj, form, change):
        # Only what the operator changed: the rest of the row may have moved
        # since the form was read (a reset, a role change in the console).
        columns = {field.name for field in obj._meta.concrete_fields}
        columns -= {"password", "session_epoch", "deletion_confirmed_at"}
        obj.save(update_fields=[name for name in form.changed_data if name in columns])

    @admin.display(description="Staff rights")
    def staff_rights(self, obj):
        return (
            "Staff access, roles and the Super Admin flag change on the staff page of the "
            "operations console, with a reason; a member's account is closed by deleting it."
        )

    @admin.display(description="Ban")
    def ban_state(self, obj):
        state = "Banned" if obj.is_banned else "Not banned"
        return (
            f"{state}. Ban or restore an account on its person page in the operations "
            "console, with a reason."
        )


@admin.register(OAuthIdentity)
class OAuthIdentityAdmin(_ReadOnlyAdmin):
    list_display = ("user", "provider", "subject", "email_at_link", "created_at")
    list_filter = ("provider",)
    search_fields = ("user__email", "subject", "email_at_link")
    readonly_fields = ("created_at",)


@admin.register(PasswordResetCode)
class PasswordResetCodeAdmin(_ReadOnlyAdmin):
    list_display = ("user", "attempts", "expires_at", "used_at", "created_at")
    search_fields = ("user__email",)
    readonly_fields = ("code_hash", "created_at")
