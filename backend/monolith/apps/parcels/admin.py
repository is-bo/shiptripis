from django.contrib import admin

from .models import DeliveryRequest, ParcelMedia, ParcelRequest
from .lifecycle import with_lifecycle


class RequestStatusFilter(admin.SimpleListFilter):
    title = "status"
    parameter_name = "status"

    def lookups(self, request, model_admin):
        return ParcelRequest.Status.choices

    def queryset(self, request, queryset):
        if self.value():
            return queryset.filter(lifecycle_status=self.value())
        return queryset


class RequestLifecycleAdminMixin:
    """A request is created and moved by the server; this page only inspects it."""

    def get_queryset(self, request):
        return with_lifecycle(super().get_queryset(request))

    def has_add_permission(self, request):  # noqa: ARG002
        return False

    def has_change_permission(self, request, obj=None):  # noqa: ARG002
        return False

    def has_delete_permission(self, request, obj=None):  # noqa: ARG002
        return False

    @admin.display(description="Status", ordering="lifecycle_status")
    def request_status(self, obj):
        return ParcelRequest.Status(obj.lifecycle_status).label


class ParcelMediaInline(admin.TabularInline):
    model = ParcelMedia
    extra = 0
    readonly_fields = ("created_at",)


@admin.register(ParcelRequest)
class ParcelRequestAdmin(RequestLifecycleAdminMixin, admin.ModelAdmin):
    list_display = (
        "id",
        "tracking_number",
        "kind",
        "sender",
        "request_status",
        "created_at",
    )
    list_filter = (RequestStatusFilter,)
    search_fields = ("sender__email", "id", "tracking_number")
    autocomplete_fields = ("sender",)
    readonly_fields = ("tracking_number",)
    date_hierarchy = "created_at"
    inlines = [ParcelMediaInline]


@admin.register(DeliveryRequest)
class DeliveryRequestAdmin(RequestLifecycleAdminMixin, admin.ModelAdmin):
    list_display = (
        "id",
        "tracking_number",
        "sender",
        "pickup_location",
        "delivery_location",
        "traveler_reward_eur_cents",
        "request_status",
    )
    list_filter = (RequestStatusFilter,)
    search_fields = ("sender__email", "title", "tracking_number")
    readonly_fields = ("tracking_number",)
    autocomplete_fields = (
        "sender",
        "pickup_location",
        "delivery_location",
    )
