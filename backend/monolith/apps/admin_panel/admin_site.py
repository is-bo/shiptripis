"""Django's technical admin shares the ShipTrip staff revocation boundary and
answers the owner only: staff work in the operations console."""

import logging
from functools import update_wrapper

from django.contrib.admin import AdminSite
from django.contrib.admin.forms import AdminAuthenticationForm
from django.contrib.auth.views import PasswordChangeView
from django.core.exceptions import ValidationError
from django.urls import path, reverse, reverse_lazy
from django.views.decorators.cache import never_cache
from django.views.decorators.csrf import csrf_protect

from .permissions import has_admin_access
from .staff_recovery_views import THROTTLED, client_ip, throttled

logger = logging.getLogger(__name__)


class StaffSignInForm(AdminAuthenticationForm):
    """Django's console sign-in with the attempt limit of password recovery;
    every refusal is logged, without the address that was typed."""

    def clean(self):
        ip = client_ip(self.request)
        email = str(self.cleaned_data.get("username") or "").strip().lower()[:254]
        if throttled("sign-in", email, ip):
            logger.warning("Console sign-in stopped by the attempt limit from %s", ip)
            raise ValidationError(THROTTLED, code="throttled")
        try:
            return super().clean()
        except ValidationError:
            logger.warning("Console sign-in refused from %s", ip)
            raise


class ShipTripAdminSite(AdminSite):
    login_form = StaffSignInForm

    def has_permission(self, request):
        return has_admin_access(request.user) and request.user.is_superuser

    def _staff_view(self, view):
        def inner(request, *args, **kwargs):
            if not has_admin_access(request.user):
                from django.contrib.auth.views import redirect_to_login

                return redirect_to_login(
                    request.get_full_path(),
                    reverse("admin:login", current_app=self.name),
                )
            return view(request, *args, **kwargs)

        wrapper = csrf_protect(never_cache(update_wrapper(inner, view)))
        wrapper.admin_site = self
        wrapper.login_url = reverse_lazy("admin:login", current_app=self.name)
        return wrapper

    def get_urls(self):
        # Every active staff role may change their own password; the technical
        # model admin stays owner-only through `has_permission`.
        return [
            path(
                "password_change/",
                self._staff_view(self.password_change),
                name="password_change",
            ),
            path(
                "password_change/done/",
                self._staff_view(self.password_change_done),
                name="password_change_done",
            ),
            *super().get_urls(),
        ]

    def password_change(self, request, extra_context=None):
        """Django's own view, with a form that saves through the one password
        writer (N1, N-D); `AdminSite` offers no setting for the form."""

        from apps.accounts.admin import OwnPasswordForm

        request.current_app = self.name
        return PasswordChangeView.as_view(
            form_class=OwnPasswordForm,
            success_url=reverse("admin:password_change_done", current_app=self.name),
            extra_context={**self.each_context(request), **(extra_context or {})},
        )(request)
