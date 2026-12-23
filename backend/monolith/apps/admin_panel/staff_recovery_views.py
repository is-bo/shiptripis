"""Pre-login staff password recovery pages (admin console phase 2).

Anonymous pages under ``/admin/password-recovery/``: ask for a code, show the
same neutral sent notice, then set a new password with the emailed code. The
service in ``staff_recovery.py`` owns proof, expiry, hashing and session
revocation; this module validates input, renders and throttles.
"""

from __future__ import annotations

import ipaddress

from django import forms
from django.conf import settings
from django.contrib import admin
from django.core.cache import cache
from django.core.exceptions import ValidationError
from django.shortcuts import redirect, render
from django.utils.crypto import salted_hmac
from django.views.decorators.cache import never_cache
from django.views.decorators.csrf import csrf_protect
from django.views.decorators.debug import sensitive_post_parameters, sensitive_variables
from django.views.decorators.http import require_http_methods

from .permissions import has_admin_access
from .staff_recovery import request_code, reset_password

THROTTLE_WINDOW_SECONDS = 15 * 60
THROTTLE_LIMITS = {
    "request": {"email": 3, "ip": 10},
    "confirm": {"email": 10, "ip": 20},
}
_THROTTLE_SALT = "admin_panel.staff_recovery.throttle"

REFUSED = "That email or code did not work. Check the details and try again."
THROTTLED = "Too many attempts. Wait a few minutes and try again."


class _CodeInput(forms.PasswordInput):
    """Readable while typed; like a password, a refused code is never shown back."""

    input_type = "text"


_NEW_PASSWORD = forms.PasswordInput(attrs={"autocomplete": "new-password"})
_EMAIL = forms.EmailInput(attrs={"autocomplete": "email", "autocapitalize": "none"})


class RecoveryRequestForm(forms.Form):
    email = forms.EmailField(max_length=254, label="Work email", widget=_EMAIL)

    def clean_email(self):
        return self.cleaned_data["email"].strip().lower()


class RecoveryConfirmForm(forms.Form):
    email = forms.EmailField(max_length=254, label="Work email", widget=_EMAIL)
    code = forms.RegexField(
        r"\A[0-9]{8}\Z",
        max_length=8,
        strip=True,
        label="8-digit code",
        widget=_CodeInput(
            attrs={
                "class": "digits",
                "inputmode": "numeric",
                "autocomplete": "one-time-code",
                "autocapitalize": "none",
                "dir": "ltr",
            }
        ),
        error_messages={"invalid": "Enter the 8-digit code from the email."},
    )
    password = forms.CharField(
        max_length=256, strip=False, label="New password", widget=_NEW_PASSWORD
    )
    password_confirm = forms.CharField(
        max_length=256,
        strip=False,
        label="Repeat the new password",
        widget=_NEW_PASSWORD,
    )

    def clean_email(self):
        return self.cleaned_data["email"].strip().lower()

    def clean(self):
        cleaned = super().clean()
        if cleaned.get("password") and cleaned.get("password") != cleaned.get(
            "password_confirm"
        ):
            self.add_error("password_confirm", "The two passwords do not match.")
        return cleaned


def _ip(request) -> str:
    """REMOTE_ADDR, or the first canonical hop when the proxy is trusted."""

    proxy = getattr(settings, "SECURE_PROXY_SSL_HEADER", None)
    if proxy and request.META.get(proxy[0]) == proxy[1]:
        first = request.META.get("HTTP_X_FORWARDED_FOR", "").partition(",")[0].strip()
        try:
            return str(ipaddress.ip_address(first))
        except ValueError:
            pass
    return str(request.META.get("REMOTE_ADDR", ""))


def _opaque(value: str) -> str:
    return salted_hmac(_THROTTLE_SALT, value, algorithm="sha256").hexdigest()


def _posted_email(request) -> str:
    return str(request.POST.get("email", "")).strip().lower()[:254]


def _consume(key: str, limit: int) -> bool | None:
    """Count one hit; None when the cache cannot be trusted."""

    try:
        for _ in range(2):
            cache.add(key, 0, timeout=THROTTLE_WINDOW_SECONDS)
            try:
                return cache.incr(key) <= limit
            except ValueError:  # evicted between add and incr: add again
                continue
    except Exception:
        return None
    return None


def _throttled(action: str, email: str, ip: str) -> bool:
    """True over budget on either key, or when the cache fails closed."""

    limits = THROTTLE_LIMITS[action]
    email_ok = _consume(
        f"staff-recovery:{action}:email:{_opaque(email)}", limits["email"]
    )
    ip_ok = _consume(f"staff-recovery:{action}:ip:{_opaque(ip)}", limits["ip"])
    return email_ok is not True or ip_ok is not True


def _render(request, stage: str, title: str, form=None, error: str = "", status=200):
    response = render(
        request,
        "admin/staff_recovery.html",
        {
            **admin.site.each_context(request),
            "title": title,
            "stage": stage,
            "form": form,
            "error": error,
        },
        status=status,
    )
    response["Cache-Control"] = "private, no-store"
    return response


def _signed_in(request):
    """Recovery is pre-login only; signed-in staff go back to the console."""

    return redirect("admin_console:overview") if has_admin_access(request.user) else None


@never_cache
@require_http_methods(["GET", "POST"])
@csrf_protect
@sensitive_post_parameters("email")
def password_recovery_request(request):
    if (away := _signed_in(request)) is not None:
        return away
    form = RecoveryRequestForm(request.POST if request.method == "POST" else None)
    if request.method == "POST":
        if _throttled("request", _posted_email(request), _ip(request)):
            return redirect("admin-password-recovery-sent")
        if form.is_valid():
            try:
                request_code(form.cleaned_data["email"])
            except Exception:
                pass  # an outbox failure must still answer neutrally
            return redirect("admin-password-recovery-sent")
        return _render(
            request, "request", "Reset your staff password", form, status=400
        )
    return _render(request, "request", "Reset your staff password", form)


@never_cache
@require_http_methods(["GET"])
def password_recovery_sent(request):
    if (away := _signed_in(request)) is not None:
        return away
    return _render(request, "sent", "Check your email")


@never_cache
@require_http_methods(["GET", "POST"])
@csrf_protect
@sensitive_post_parameters("email", "code", "password", "password_confirm")
@sensitive_variables("form", "changed")
def password_recovery_confirm(request):
    if (away := _signed_in(request)) is not None:
        return away
    title = "Choose a new password"
    form = RecoveryConfirmForm(request.POST if request.method == "POST" else None)
    if request.method == "GET":
        return _render(request, "confirm", title, form)
    if _throttled("confirm", _posted_email(request), _ip(request)):
        return _render(
            request, "confirm", title, RecoveryConfirmForm(), THROTTLED, status=429
        )
    if not form.is_valid():
        return _render(request, "confirm", title, form, status=400)
    error = ""
    try:
        changed = reset_password(
            form.cleaned_data["email"],
            form.cleaned_data["code"],
            form.cleaned_data["password"],
        )
    except ValidationError as exc:
        form.add_error("password", exc)
        changed = None
    except Exception:
        changed = False
    if changed is True:
        return redirect("admin:login")
    if changed is False:
        error = REFUSED
    return _render(request, "confirm", title, form, error, status=400)
