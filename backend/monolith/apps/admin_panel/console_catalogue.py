"""Parcel category catalogue editor in the staff console.

The catalogue rules stay where they already live: `ParcelCategory.clean` for
the row rules, `apps.parcels.catalogue.category_tree` for what a destination
may actually select and what is offered publicly. These views only edit rows.

Every write re-checks `manage_settings` and `view_settings` on the acting
staff row after locking it, locks the category rows in the same
`(sort_order, key)` order posting uses (`category_tree(..., lock=True)`), and
records one audit row per change with the required reason.
"""

from __future__ import annotations

import hashlib
import json
import re
from collections import defaultdict
from functools import wraps
from uuid import uuid4

from django import forms
from django.contrib import messages
from django.contrib.auth import get_user_model
from django.core.exceptions import PermissionDenied, ValidationError
from django.db import IntegrityError, transaction
from django.http import Http404, HttpResponseNotAllowed
from django.shortcuts import get_object_or_404, redirect
from django.urls import reverse

from apps.locations.models import Country
from apps.parcels.catalogue import category_labels, category_tree
from apps.parcels.models import ParcelCategory, category_key_validator

from .console_forms import ConsoleForm
from .console_two_step import require_fresh_two_step
from .permissions import has_all_admin_permissions, staff_member_required
from .services import record_admin_action

VIEW_PERMISSION = "view_settings"
MANAGE_PERMISSION = "manage_settings"

AUDIT_CREATED = "parcel_category.created"
AUDIT_UPDATED = "parcel_category.updated"

NONCE_KEY = "catalogue_form_nonces"
MAX_NONCES = 20
FORM_EXPIRED = (
    "This form was already submitted or has expired. Reload the page and try again."
)
STALE_EDIT = "This category changed since the form was opened. Nothing was saved."

#: The seeded Material icon tokens. Anything else is refused so the client's
#: icon map never receives a token it cannot resolve.
ICON_TOKENS = (
    "apparel",
    "brush",
    "cake",
    "category",
    "checkroom",
    "description",
    "devices",
    "headphones",
    "hiking",
    "laptop",
    "local_florist",
    "local_mall",
    "medication",
    "restaurant",
    "rice_bowl",
    "smartphone",
    "soap",
    "spa",
    "watch",
)
_SAFE_TOKEN = re.compile(r"^[a-z0-9_]{1,64}$")


def _icon_choices(current: str = "") -> list[tuple[str, str]]:
    tokens = set(ICON_TOKENS)
    # An existing safe token outside the seed list stays selectable so editing
    # another field never silently replaces the stored icon.
    if current and _SAFE_TOKEN.fullmatch(current):
        tokens.add(current)
    return [("", "No icon")] + [(token, token) for token in sorted(tokens)]


def _country_choices(selected: tuple[str, ...] | list[str] = ()) -> list[tuple[str, str]]:
    """Every `locations.Country` row, plus stored codes no Country row carries.

    Inactive countries are listed with a marker and stay selectable, so a
    submitted edit keeps every block the row already had.
    """
    choices = []
    known: set[str] = set()
    for country in Country.objects.order_by("name", "code"):
        label = f"{country.name} ({country.code})"
        if not country.active:
            label += " — inactive"
        choices.append((country.code, label))
        known.add(country.code)
    for code in sorted(set(selected) - known):
        choices.append((code, f"{code} — not in the country catalogue"))
    return choices


def category_state(row: ParcelCategory) -> dict:
    """The audited, fingerprintable view of one row."""
    return {
        "key": row.key,
        "parent_id": row.parent_id,
        "label_en": row.label_en,
        "label_fr": row.label_fr,
        "label_ar": row.label_ar,
        "icon": row.icon,
        "sort_order": row.sort_order,
        "blocked_destination_countries": list(row.blocked_destination_countries or []),
        "active": bool(row.active),
        "requires_approval": bool(row.requires_approval),
    }


def state_token(state: dict) -> str:
    """A token a form carries so a stale edit cannot overwrite a newer one."""
    payload = json.dumps(state, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def _issue_nonce(request) -> str:
    tokens = request.session.get(NONCE_KEY)
    tokens = [t for t in tokens if isinstance(t, str)] if isinstance(tokens, list) else []
    token = uuid4().hex
    request.session[NONCE_KEY] = tokens[-(MAX_NONCES - 1):] + [token]
    return token


def _consume_nonce(request, token: str) -> bool:
    tokens = request.session.get(NONCE_KEY)
    if not isinstance(tokens, list) or not token or token not in tokens:
        return False
    remaining = [t for t in tokens if t != token]
    request.session[NONCE_KEY] = remaining
    return True


def catalogue_write_required(view):
    """Staff wrapper for write routes: `manage_settings` AND `view_settings`.

    The atomic handlers repeat the check on the locked actor row, so a role
    downgrade committed just before the write still refuses it.
    """

    @staff_member_required
    @wraps(view)
    def wrapped(request, *args, **kwargs):
        if not has_all_admin_permissions(
            request.user, MANAGE_PERMISSION, VIEW_PERMISSION
        ):
            raise PermissionDenied(
                "Managing parcel categories requires manage_settings and view_settings."
            )
        return view(request, *args, **kwargs)

    return wrapped


def _locked_actor(request):
    """Lock and re-read the acting staff row; refuses a downgraded actor."""
    User = get_user_model()
    actor = (
        User.objects.select_for_update(no_key=True)
        .filter(pk=request.user.pk)
        .first()
    )
    if actor is None or not has_all_admin_permissions(
        actor, MANAGE_PERMISSION, VIEW_PERMISSION
    ):
        raise PermissionDenied(
            "Managing parcel categories requires manage_settings and view_settings."
        )
    return actor


def _lock_categories() -> list[ParcelCategory]:
    # Same order posting takes in `category_tree(lock=True)`: sort_order, key.
    return list(
        ParcelCategory.objects.select_for_update().order_by("sort_order", "key")
    )


def _add_model_errors(form: forms.Form, exc: Exception) -> None:
    if isinstance(exc, ValidationError) and hasattr(exc, "message_dict"):
        for field, errors in exc.message_dict.items():
            target = field if field in form.fields else None
            for error in errors:
                form.add_error(target, error)
        return
    if isinstance(exc, ValidationError):
        for error in exc.messages:
            form.add_error(None, error)
        return
    form.add_error(
        "key", "A category with this key already exists. Keys are permanent."
    )


class CategoryBaseForm(ConsoleForm):
    label_en = forms.CharField(max_length=120, label="English label")
    label_fr = forms.CharField(max_length=120, label="French label")
    label_ar = forms.CharField(
        max_length=120,
        label="Arabic label",
        widget=forms.TextInput(attrs={"dir": "rtl", "lang": "ar"}),
    )
    icon = forms.ChoiceField(label="Icon", required=False)
    sort_order = forms.IntegerField(
        label="Order",
        min_value=-1_000_000,
        max_value=1_000_000,
        help_text="Lower numbers appear first. Children are ordered inside their parent.",
    )
    blocked_destination_countries = forms.MultipleChoiceField(
        label="Blocked destination countries",
        required=False,
        widget=forms.CheckboxSelectMultiple,
        help_text=(
            "Destinations this category may not be delivered to. Inactive countries "
            "and codes already blocked on the row stay listed so a block is never "
            "dropped silently. A child also inherits every block set on its parent."
        ),
    )
    active = forms.BooleanField(
        required=False,
        label="Active — offered to senders",
        widget=forms.CheckboxInput(attrs={"class": "st-cat-switch-input"}),
        help_text=(
            "Off hides this category and its children from new parcels. A child "
            "cannot be offered while its parent is off. Existing declarations and "
            "funded deals are untouched."
        ),
    )
    requires_approval = forms.BooleanField(
        required=False,
        label="Requires approval",
        widget=forms.CheckboxInput(attrs={"class": "st-cat-switch-input"}),
        help_text=(
            "Posting a parcel in this category needs approval first. A child of a "
            "category that requires approval requires it too."
        ),
    )
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Recorded in the audit log for this change.",
    )

    def __init__(
        self,
        *args,
        current_icon: str = "",
        selected_countries: tuple[str, ...] | list[str] = (),
        **kwargs,
    ):
        super().__init__(*args, **kwargs)
        self.fields["icon"].choices = _icon_choices(current_icon)
        self.fields["blocked_destination_countries"].choices = _country_choices(
            selected_countries
        )


class CategoryCreateForm(CategoryBaseForm):
    key = forms.CharField(
        max_length=32,
        label="Key",
        validators=[category_key_validator],
        help_text=(
            "Lowercase letters, digits and underscores. The key is permanent: "
            "historical parcel declarations keep it."
        ),
    )
    parent = forms.ModelChoiceField(
        queryset=ParcelCategory.objects.none(),
        required=False,
        label="Parent category",
        empty_label="No parent (top-level category)",
        help_text=(
            "Choose a top-level category to make this a child. One level only, and "
            "the parent cannot change after creation. The child inherits the "
            "parent's off state, destination blocks and approval requirement."
        ),
    )

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields["parent"].queryset = ParcelCategory.objects.filter(
            parent__isnull=True
        ).order_by("sort_order", "key")
        # Same starting point as the model: a new category starts active.
        if not self.is_bound:
            self.initial.setdefault("active", True)


class CategoryEditForm(CategoryBaseForm):
    """Edit form: key and parent are deliberately absent and immutable."""


def _values_from_cleaned(cleaned: dict) -> dict:
    return {
        "label_en": cleaned["label_en"],
        "label_fr": cleaned["label_fr"],
        "label_ar": cleaned["label_ar"],
        "icon": cleaned["icon"] or "",
        "sort_order": cleaned["sort_order"],
        "blocked_destination_countries": sorted(
            set(cleaned["blocked_destination_countries"])
        ),
        "active": bool(cleaned["active"]),
        "requires_approval": bool(cleaned["requires_approval"]),
    }


def _render_page(request, template: str, context: dict, *, status: int = 200):
    from .console_views import _render

    return _render(request, template, context, status=status)


def _catalogue_url() -> str:
    return reverse("admin_console:catalogue")


def _edit_url(pk: int) -> str:
    return reverse("admin_console:catalogue-edit", args=(pk,))


def _present_row(
    row: ParcelCategory,
    parent: ParcelCategory | None,
    *,
    has_children: bool,
    public_roots: set[str],
    public_children: set[str],
    countries: dict[str, Country],
    may_manage: bool,
) -> dict:
    blocks = list(row.blocked_destination_countries or [])
    parent_blocks = list(parent.blocked_destination_countries or []) if parent else []
    inherited_blocks = sorted(set(parent_blocks))
    effective_blocks = sorted(set(blocks) | set(parent_blocks))
    effective_active = bool(row.active) and (bool(parent.active) if parent else True)
    effective_approval = bool(row.requires_approval) or (
        bool(parent.requires_approval) if parent else False
    )
    is_group = parent is None and has_children

    if not effective_active:
        availability = (
            "Not offered — parent is off"
            if parent is not None and not parent.active and row.active
            else "Not offered — off"
        )
        tone = "mute"
    elif is_group:
        availability = "Grouping only — senders choose a child"
        tone = "info"
    elif row.key in public_roots or row.key in public_children:
        availability = "Selectable today"
        if effective_approval:
            availability += " — approval required"
        tone = "ok"
    else:
        availability = "Not offered"
        tone = "mute"

    inherited_notes = []
    if parent is not None:
        if not parent.active:
            inherited_notes.append(
                f"Parent “{parent.key}” is off, so this child cannot be offered."
            )
        if parent.requires_approval:
            inherited_notes.append(
                f"Parent “{parent.key}” requires approval, so this child does too."
            )
        if inherited_blocks:
            inherited_notes.append(
                "Parent blocks destinations: " + ", ".join(inherited_blocks) + "."
            )

    def _block_label(code: str) -> str:
        country = countries.get(code)
        if country is None:
            return f"{code} (not in country catalogue)"
        if not country.active:
            return f"{country.name} ({code}) — inactive"
        return f"{country.name} ({code})"

    return {
        "pk": row.pk,
        "key": row.key,
        "labels": category_labels(row),
        "icon": row.icon,
        "sort_order": row.sort_order,
        "active": bool(row.active),
        "active_tone": "ok" if row.active else "mute",
        "requires_approval": bool(row.requires_approval),
        "is_child": parent is not None,
        "is_group": is_group,
        "availability": availability,
        "availability_tone": tone,
        "block_chips": [_block_label(code) for code in blocks],
        "inherited_blocks": inherited_blocks,
        "effective_blocks": effective_blocks,
        "inherited_notes": inherited_notes,
        "effective_active": effective_active,
        "effective_approval": effective_approval,
        "edit_url": _edit_url(row.pk) if may_manage else "",
    }


def catalogue(request):
    """Ordered parents and children, disabled rows included, with availability."""

    rows = list(ParcelCategory.objects.order_by("sort_order", "key"))
    public_roots: set[str] = set()
    public_children: set[str] = set()
    for root, children in category_tree():
        public_roots.add(root.key)
        public_children.update(child.key for child in children)
    countries = Country.objects.in_bulk()
    children_by_parent: dict[int, list[ParcelCategory]] = defaultdict(list)
    for row in rows:
        if row.parent_id is not None:
            children_by_parent[row.parent_id].append(row)
    may_manage = has_all_admin_permissions(
        request.user, MANAGE_PERMISSION, VIEW_PERMISSION
    )

    groups = []
    for root in rows:
        if root.parent_id is not None:
            continue
        children = children_by_parent.get(root.pk, [])
        presented_root = _present_row(
            root,
            None,
            has_children=bool(children),
            public_roots=public_roots,
            public_children=public_children,
            countries=countries,
            may_manage=may_manage,
        )
        if presented_root["is_group"]:
            offered = [child for child in children if child.key in public_children]
            if root.active and not offered:
                presented_root["availability"] = (
                    "Grouping only — no child is currently offered"
                )
                presented_root["availability_tone"] = "mute"
        groups.append(
            {
                "root": presented_root,
                "children": [
                    _present_row(
                        child,
                        root,
                        has_children=False,
                        public_roots=public_roots,
                        public_children=public_children,
                        countries=countries,
                        may_manage=may_manage,
                    )
                    for child in children
                ],
            }
        )

    return _render_page(
        request,
        "admin/console/catalogue.html",
        {
            "title": "Parcel catalogue",
            "groups": groups,
            "total_count": len(rows),
            "may_manage": may_manage,
        },
    )


def _edit_parent_summary(parent: ParcelCategory | None) -> dict | None:
    if parent is None:
        return None
    return {
        "key": parent.key,
        "active": bool(parent.active),
        "requires_approval": bool(parent.requires_approval),
        "blocked": list(parent.blocked_destination_countries or []),
    }


def _render_form(
    request,
    form,
    *,
    mode: str,
    row: ParcelCategory | None = None,
    parent: ParcelCategory | None = None,
    nonce: str,
    expected_state: str,
    status: int = 200,
):
    if mode == "new":
        title = "Add a parcel category"
        description = (
            "Create a top-level category, or a child of an existing top-level "
            "category. The key and the parent are fixed once saved."
        )
        form_action = "create"
        submit_label = "Add category"
        back_url = _catalogue_url()
    else:
        title = f"Edit {row.label_en}"
        description = (
            "Change labels, icon, order, destination blocks or switches. Every "
            "change needs a reason and a fresh two-step code, and writes one audit "
            "row."
        )
        form_action = "update"
        submit_label = "Save changes"
        back_url = f"{_catalogue_url()}#st-category-{row.pk}"
    return _render_page(
        request,
        "admin/console/catalogue_form.html",
        {
            "title": title,
            "description": description,
            "form": form,
            "mode": mode,
            "row": row,
            "parent": parent,
            "parent_summary": _edit_parent_summary(parent),
            "form_action": form_action,
            "form_nonce": nonce,
            "expected_state": expected_state,
            "submit_label": submit_label,
            "back_url": back_url,
        },
        status=status,
    )


@catalogue_write_required
def catalogue_new(request):
    if request.method == "GET":
        form = CategoryCreateForm()
        return _render_form(
            request, form, mode="new", nonce=_issue_nonce(request), expected_state=""
        )
    if request.method != "POST":
        return HttpResponseNotAllowed(["GET", "POST"])
    if not _consume_nonce(request, request.POST.get("form_nonce", "")):
        messages.error(request, FORM_EXPIRED)
        return redirect("admin_console:catalogue-new")
    if (refused := require_fresh_two_step(request, request.path)) is not None:
        return refused
    if request.POST.get("action") != "create":
        messages.error(request, "Unknown action. Nothing was saved.")
        return redirect("admin_console:catalogue-new")

    with transaction.atomic():
        actor = _locked_actor(request)
        _lock_categories()
        form = CategoryCreateForm(request.POST)
        if not form.is_valid():
            outcome = ("invalid", None)
        else:
            cleaned = form.cleaned_data
            key = cleaned["key"]
            parent = cleaned["parent"]
            if ParcelCategory.objects.filter(key=key).exists():
                form.add_error(
                    "key",
                    "A category with this key already exists. Keys are permanent.",
                )
                outcome = ("invalid", None)
            elif parent is not None and parent.parent_id is not None:
                form.add_error("parent", "A parent must itself be a top-level category.")
                outcome = ("invalid", None)
            else:
                values = _values_from_cleaned(cleaned)
                try:
                    with transaction.atomic():
                        row = ParcelCategory.objects.create(
                            key=key, parent=parent, **values
                        )
                except (ValidationError, IntegrityError) as exc:
                    _add_model_errors(form, exc)
                    outcome = ("invalid", None)
                else:
                    record_admin_action(
                        actor=actor,
                        action=AUDIT_CREATED,
                        target=row,
                        before={},
                        after=category_state(row),
                        reason=cleaned["reason"],
                    )
                    outcome = ("saved", row)

    state, row = outcome
    if state == "invalid":
        return _render_form(
            request,
            form,
            mode="new",
            nonce=_issue_nonce(request),
            expected_state="",
            status=200,
        )
    messages.success(request, f"Category “{row.key}” was added and audited.")
    return redirect(f"{_catalogue_url()}#st-category-{row.pk}")


@catalogue_write_required
def catalogue_edit(request, pk: int):
    if request.method == "GET":
        row = get_object_or_404(ParcelCategory, pk=pk)
        parent = row.parent
        form = CategoryEditForm(
            current_icon=row.icon,
            selected_countries=row.blocked_destination_countries or (),
        )
        form.initial = {
            "label_en": row.label_en,
            "label_fr": row.label_fr,
            "label_ar": row.label_ar,
            "icon": row.icon,
            "sort_order": row.sort_order,
            "blocked_destination_countries": list(row.blocked_destination_countries or []),
            "active": bool(row.active),
            "requires_approval": bool(row.requires_approval),
        }
        return _render_form(
            request,
            form,
            mode="edit",
            row=row,
            parent=parent,
            nonce=_issue_nonce(request),
            expected_state=state_token(category_state(row)),
        )
    if request.method != "POST":
        return HttpResponseNotAllowed(["GET", "POST"])
    back = _edit_url(pk)
    if not _consume_nonce(request, request.POST.get("form_nonce", "")):
        messages.error(request, FORM_EXPIRED)
        return redirect(back)
    if (refused := require_fresh_two_step(request, request.path)) is not None:
        return refused
    if request.POST.get("action") != "update":
        messages.error(request, "Unknown action. Nothing was saved.")
        return redirect(back)

    form = None
    row = None
    locked_parent = None
    current_token = ""
    with transaction.atomic():
        actor = _locked_actor(request)
        rows = _lock_categories()
        row = next((candidate for candidate in rows if candidate.pk == pk), None)
        if row is None:
            raise Http404
        locked_parent = next(
            (candidate for candidate in rows if candidate.pk == row.parent_id), None
        ) if row.parent_id is not None else None
        before = category_state(row)
        current_token = state_token(before)
        form = CategoryEditForm(
            request.POST,
            current_icon=row.icon,
            selected_countries=row.blocked_destination_countries or (),
        )
        tampered = _immutables_tampered(request.POST, row)
        if tampered:
            outcome = ("error", tampered, None)
        elif request.POST.get("expected_state", "") != current_token:
            outcome = ("stale", STALE_EDIT, None)
        elif not form.is_valid():
            outcome = ("invalid", None, None)
        else:
            cleaned = form.cleaned_data
            values = _values_from_cleaned(cleaned)
            after_preview = {**before, **values}
            if after_preview == before:
                outcome = ("noop", None, None)
            else:
                for field, value in values.items():
                    setattr(row, field, value)
                try:
                    with transaction.atomic():
                        row.save()
                except (ValidationError, IntegrityError) as exc:
                    for field in values:
                        setattr(row, field, before[field])
                    _add_model_errors(form, exc)
                    outcome = ("invalid", None, None)
                else:
                    record_admin_action(
                        actor=actor,
                        action=AUDIT_UPDATED,
                        target=row,
                        before=before,
                        after=category_state(row),
                        reason=cleaned["reason"],
                    )
                    outcome = ("saved", None, row)

    state, message, saved = outcome
    if state == "invalid":
        return _render_form(
            request,
            form,
            mode="edit",
            row=row,
            parent=locked_parent,
            nonce=_issue_nonce(request),
            expected_state=current_token,
            status=200,
        )
    if state in ("error", "stale"):
        messages.error(request, message)
        return redirect(back)
    if state == "noop":
        messages.info(
            request, "Nothing changed: the category already has those values."
        )
        return redirect(back)
    messages.success(request, f"Category “{saved.key}” was updated and audited.")
    return redirect(f"{_catalogue_url()}#st-category-{saved.pk}")


def _immutables_tampered(post, row: ParcelCategory) -> str:
    if "key" in post and post.get("key", "") != row.key:
        return "A category key cannot change after creation. Nothing was saved."
    if "parent" in post:
        sent = (post.get("parent") or "").strip()
        expected = "" if row.parent_id is None else str(row.parent_id)
        if sent != expected:
            return "A category's parent cannot change after creation. Nothing was saved."
    return ""
