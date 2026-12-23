"""Parcel category catalogue editor in the staff console.

The catalogue rules stay where they already live: `ParcelCategory.clean` for
the row rules, `apps.parcels.catalogue` for what a destination may actually
select and what is offered publicly. These views only edit rows.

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
from decimal import Decimal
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
from django.utils.html import format_html

from apps.core.templatetags.console import CATEGORY_ICONS
from apps.locations.models import Country
from apps.parcels.catalogue import (
    category_labels,
    category_tree,
    effective_approval,
    effective_prompt,
    effective_weight,
)
from apps.parcels.models import ParcelCategory, category_key_validator

from .console_forms import ConsoleForm
from .console_two_step import require_fresh_two_step, take_kept_form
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
STALE_EDIT = (
    "This category or its parent changed since the form was opened. Nothing was saved."
)

APPROVAL_CHOICES_CHILD = (
    ("inherit", "Follow the group"),
    ("on", "Staff approve first"),
    ("off", "No approval"),
)
APPROVAL_CHOICES_ROOT = (
    ("on", "Staff approve first"),
    ("off", "No approval"),
)
PROOF_MODE_CHOICES = (
    (ParcelCategory.ProofMode.INHERIT, "Follow the group"),
    (ParcelCategory.ProofMode.REQUIRED, "Ask for a proof"),
    (ParcelCategory.ProofMode.OFF, "No proof"),
)
PROOF_MODE_CHOICES_ROOT = (
    (ParcelCategory.ProofMode.INHERIT, "Usual rule, no proof"),
    (ParcelCategory.ProofMode.REQUIRED, "Ask for a proof"),
    (ParcelCategory.ProofMode.OFF, "No proof"),
)
WEIGHT_MODE_CHOICES = (
    (ParcelCategory.WeightMode.INHERIT, "Follow the group"),
    (ParcelCategory.WeightMode.ACTUAL, "Weighed"),
    (ParcelCategory.WeightMode.ENVELOPE, "Counted as an envelope"),
)
WEIGHT_MODE_CHOICES_ROOT = (
    (ParcelCategory.WeightMode.INHERIT, "Usual rule, weighed"),
    (ParcelCategory.WeightMode.ACTUAL, "Weighed"),
    (ParcelCategory.WeightMode.ENVELOPE, "Counted as an envelope"),
)

APPROVAL_WORDS = (
    "A paid parcel stays hidden until staff approve it. "
    "If it is rejected, the sender gets everything back."
)
APPROVAL_HELP = f"{APPROVAL_WORDS} A needed proof always means approval too."
WEIGHT_HELP = (
    "A weighed category counts the total of its line. "
    "An envelope counts once per parcel."
)

# One explicit list drives the audit state, form initial values and saved values.
EDITABLE_FIELDS = (
    "label_en",
    "label_fr",
    "label_ar",
    "icon",
    "sort_order",
    "blocked_destination_countries",
    "active",
    "requires_approval",
    "proof_mode",
    "proof_prompt_en",
    "proof_prompt_fr",
    "proof_prompt_ar",
    "weight_mode",
    "default_weight_kg",
)
STATE_FIELDS = ("key", "parent_id", *EDITABLE_FIELDS)

#: The seeded Material icon tokens. Anything else is refused so the client's
#: icon map never receives a token it cannot resolve.
#: The app's icon names, with the words staff read for them.
ICON_WORDS = {
    "apparel": "Shirt",
    "brush": "Brush",
    "cake": "Cake",
    "category": "Shapes",
    "checkroom": "Hanger",
    "description": "Page",
    "devices": "Devices",
    "headphones": "Headphones",
    "hiking": "Hiker",
    "laptop": "Laptop",
    "local_florist": "Flower",
    "local_mall": "Shopping bag",
    "medication": "Medicine",
    "restaurant": "Fork and knife",
    "rice_bowl": "Rice bowl",
    "smartphone": "Phone",
    "soap": "Soap",
    "spa": "Leaf",
    "watch": "Watch",
}
_SAFE_TOKEN = re.compile(r"^[a-z0-9_]{1,64}$")


class ApprovalSwitch(forms.CheckboxInput):
    """On/off switch with a hidden off fallback for a required choice field.

    Missing or unknown submitted values still fail the field's own validation.
    """

    def __init__(self, attrs=None):
        super().__init__(
            {"role": "switch", **(attrs or {})},
            check_test=lambda value: value is True or value == "on",
        )

    def format_value(self, value):
        return "on"

    def use_required_attribute(self, initial):
        # The hidden off fallback lets the switch be unchecked; the server
        # still refuses a missing value.
        return False

    def value_from_datadict(self, data, files, name):
        return data.get(name)

    def render(self, name, value, attrs=None, renderer=None):
        checkbox = super().render(name, value, attrs, renderer=renderer)
        return format_html(
            '<input type="hidden" name="{}" value="off">{}', name, checkbox
        )


def _icon_choices(current: str = "") -> list[tuple[str, str]]:
    tokens = set(ICON_WORDS)
    # An existing safe token outside the seed list stays selectable so editing
    # another field never silently replaces the stored icon.
    if current and _SAFE_TOKEN.fullmatch(current):
        tokens.add(current)
    return [("", "No icon")] + [
        (token, ICON_WORDS.get(token, token)) for token in sorted(tokens)
    ]


def _country_choices(selected: tuple[str, ...] | list[str] = ()) -> list[tuple[str, str]]:
    """Every `locations.Country` row, plus stored codes no Country row carries.

    Inactive countries are listed with a marker and stay selectable, so a
    submitted edit keeps every block the row already had.
    """
    choices = []
    known: set[str] = set()
    for country in Country.objects.order_by("name", "code"):
        label = country.name if country.active else f"{country.name} (inactive)"
        choices.append((country.code, label))
        known.add(country.code)
    for code in sorted(set(selected) - known):
        choices.append((code, f"{code} (not in the country catalogue)"))
    return choices


def _weight_state(value) -> str | None:
    if value is None:
        return None
    return f"{Decimal(value):.2f}"


def _normalize_fields(fields: dict, *, weight_text: bool) -> dict:
    """Canonical editable values; null and false stay distinct."""
    normalized = {}
    for field in EDITABLE_FIELDS:
        value = fields[field]
        if field in ("icon", "proof_prompt_en", "proof_prompt_fr", "proof_prompt_ar"):
            value = value or ""
        elif field == "blocked_destination_countries":
            value = sorted(set(value or []))
        elif field == "active":
            value = bool(value)
        elif field == "default_weight_kg" and value is not None:
            value = (
                _weight_state(value)
                if weight_text
                else Decimal(value).quantize(Decimal("0.01"))
            )
        normalized[field] = value
    return normalized


def _state_from_fields(fields: dict) -> dict:
    """Canonical JSON-safe state: null and false stay distinct; Decimal is text."""
    state = {field: fields[field] for field in STATE_FIELDS}
    state.update(_normalize_fields(fields, weight_text=True))
    return state


def category_state(row: ParcelCategory) -> dict:
    """The audited, fingerprintable view of one row."""
    return _state_from_fields({field: getattr(row, field) for field in STATE_FIELDS})


def state_token(state: dict) -> str:
    """A token a form carries so a stale edit cannot overwrite a newer one."""
    payload = json.dumps(state, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def _edit_token(row: ParcelCategory, parent: ParcelCategory | None) -> str:
    """Fingerprint the row and its parent so a change to either makes an edit stale."""
    return state_token(
        {
            "row": category_state(row),
            "parent": category_state(parent) if parent is not None else None,
        }
    )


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
    if "key" in form.fields:
        form.add_error(
            "key", "A category with this key already exists. Keys are permanent."
        )
    else:
        form.add_error(
            None, "This change conflicts with an existing category. Nothing was saved."
        )


class CategoryBaseForm(ConsoleForm):
    label_en = forms.CharField(
        max_length=120, label="English", widget=forms.TextInput(attrs={"lang": "en"})
    )
    label_fr = forms.CharField(
        max_length=120, label="French", widget=forms.TextInput(attrs={"lang": "fr"})
    )
    label_ar = forms.CharField(
        max_length=120,
        label="Arabic",
        widget=forms.TextInput(attrs={"dir": "rtl", "lang": "ar"}),
    )
    icon = forms.ChoiceField(label="Icon in the app", required=False)
    sort_order = forms.IntegerField(
        label="Order",
        min_value=-1_000_000,
        max_value=1_000_000,
        help_text="Lower numbers come first, inside the group.",
    )
    blocked_destination_countries = forms.MultipleChoiceField(
        label="Do not deliver to",
        required=False,
        widget=forms.CheckboxSelectMultiple,
        help_text=(
            "Tick a country to block this category there. Where the group is "
            "blocked, it is blocked too. Countries switched off stay listed, so "
            "no block is lost."
        ),
    )
    active = forms.BooleanField(
        required=False,
        label="Offered to senders",
        widget=forms.CheckboxInput(attrs={"role": "switch"}),
        help_text=(
            "When off, it and anything inside it is hidden from new parcels. "
            "Parcels already posted and paid deliveries do not change."
        ),
    )
    requires_approval = forms.ChoiceField(
        choices=APPROVAL_CHOICES_CHILD,
        label="Approval before it goes live",
        widget=forms.RadioSelect,
    )
    proof_mode = forms.ChoiceField(
        choices=PROOF_MODE_CHOICES,
        label="Proof from the sender",
        widget=forms.RadioSelect,
    )
    proof_prompt_en = forms.CharField(
        max_length=240,
        required=False,
        label="English",
        widget=forms.Textarea(attrs={"rows": 3, "lang": "en"}),
    )
    proof_prompt_fr = forms.CharField(
        max_length=240,
        required=False,
        label="French",
        widget=forms.Textarea(attrs={"rows": 3, "lang": "fr"}),
    )
    proof_prompt_ar = forms.CharField(
        max_length=240,
        required=False,
        label="Arabic",
        widget=forms.Textarea(attrs={"rows": 3, "dir": "rtl", "lang": "ar"}),
    )
    weight_mode = forms.ChoiceField(
        choices=WEIGHT_MODE_CHOICES,
        label="How it is weighed",
        help_text=WEIGHT_HELP,
    )
    default_weight_kg = forms.DecimalField(
        required=False,
        min_value=Decimal("0.01"),
        max_value=Decimal("100.00"),
        max_digits=5,
        decimal_places=2,
        label="Envelope weight",
        help_text=(
            "Only for an envelope. From 0.01 to 100 kg, or empty for the usual weight."
        ),
    )
    reason = forms.CharField(
        max_length=500,
        label="Why you change it",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Saved in the audit log.",
    )

    def __init__(
        self,
        *args,
        current_icon: str = "",
        selected_countries: tuple[str, ...] | list[str] = (),
        is_root: bool = False,
        **kwargs,
    ):
        super().__init__(*args, **kwargs)
        self.is_root = is_root
        self.fields["icon"].choices = _icon_choices(current_icon)
        self.fields["blocked_destination_countries"].choices = _country_choices(
            selected_countries
        )
        approval = self.fields["requires_approval"]
        if is_root:
            approval.choices = APPROVAL_CHOICES_ROOT
            approval.widget = ApprovalSwitch()
            approval.label = "Staff approve first"
            approval.help_text = APPROVAL_HELP
            self.fields["sort_order"].help_text = "Lower numbers come first."
            self.fields["proof_mode"].choices = PROOF_MODE_CHOICES_ROOT
            self.fields["weight_mode"].choices = WEIGHT_MODE_CHOICES_ROOT
        else:
            approval.choices = APPROVAL_CHOICES_CHILD

    def _is_root(self, cleaned: dict) -> bool:
        return self.is_root

    def clean(self):
        cleaned = super().clean()
        approval = cleaned.get("requires_approval")
        if approval == "inherit":
            if self._is_root(cleaned):
                self.add_error(
                    "requires_approval",
                    "A category on its own has no group to follow. "
                    "Choose Staff approve first or No approval.",
                )
            else:
                cleaned["requires_approval"] = None
        elif approval == "on":
            cleaned["requires_approval"] = True
        elif approval == "off":
            cleaned["requires_approval"] = False

        proof_mode = cleaned.get("proof_mode")
        prompts = {}
        for lang in ("en", "fr", "ar"):
            field = f"proof_prompt_{lang}"
            if field in cleaned:
                cleaned[field] = (cleaned[field] or "").strip()
            prompts[lang] = cleaned.get(field, "")
        if proof_mode == ParcelCategory.ProofMode.REQUIRED:
            for lang, value in prompts.items():
                field = f"proof_prompt_{lang}"
                if not value and field not in self.errors:
                    self.add_error(field, "Write what to show in this language.")
        elif proof_mode in (
            ParcelCategory.ProofMode.INHERIT,
            ParcelCategory.ProofMode.OFF,
        ):
            for lang, value in prompts.items():
                if value:
                    self.add_error(
                        f"proof_prompt_{lang}",
                        "Leave this empty unless a proof is asked.",
                    )

        weight_mode = cleaned.get("weight_mode")
        if (
            weight_mode
            in (
                ParcelCategory.WeightMode.INHERIT,
                ParcelCategory.WeightMode.ACTUAL,
            )
            and cleaned.get("default_weight_kg") is not None
        ):
            self.add_error(
                "default_weight_kg",
                "An envelope weight is only for a category counted as an envelope.",
            )
        return cleaned


class CategoryCreateForm(CategoryBaseForm):
    key = forms.CharField(
        max_length=32,
        label="Stored name",
        validators=[category_key_validator],
        help_text="Small letters, digits and _ only. Members never see it.",
    )
    parent = forms.ModelChoiceField(
        queryset=ParcelCategory.objects.none(),
        required=False,
        label="Group",
        empty_label="On its own",
        help_text=(
            "Only one level. A category sits in a group, or on its own. It cannot "
            "be offered while its group is off."
        ),
    )

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        parents = self.fields["parent"]
        parents.queryset = ParcelCategory.objects.filter(
            parent__isnull=True
        ).order_by("sort_order", "key")
        parents.label_from_instance = lambda row: row.label_en
        self.fields["active"].help_text = "When off, senders do not see it yet."
        self.fields["reason"].label = "Why you add it"
        # A new category starts inactive; the operator turns it on deliberately.
        if not self.is_bound:
            self.initial.setdefault("proof_mode", ParcelCategory.ProofMode.INHERIT)
            self.initial.setdefault("weight_mode", ParcelCategory.WeightMode.INHERIT)

    def _is_root(self, cleaned: dict) -> bool:
        return cleaned.get("parent") is None


class CategoryEditForm(CategoryBaseForm):
    """Edit form: key and parent are deliberately absent and immutable."""


def _values_from_cleaned(cleaned: dict) -> dict:
    return _normalize_fields(cleaned, weight_text=False)


def _approval_initial(value, *, is_root: bool) -> str:
    if value is True:
        return "on"
    if value is False:
        return "off"
    return "off" if is_root else "inherit"


def _form_initial(row: ParcelCategory) -> dict:
    row_fields = {field: getattr(row, field) for field in EDITABLE_FIELDS}
    initial = _normalize_fields(row_fields, weight_text=False)
    initial["requires_approval"] = _approval_initial(
        row.requires_approval, is_root=row.parent_id is None
    )
    return initial


PROOF_MEANS_APPROVAL = "A needed proof always means approval."
FROM_GROUP = "Follows the group"
SET_HERE = "Set here"


def _effective_summary(row: ParcelCategory, parent: ParcelCategory | None) -> dict:
    """What `apps.parcels.catalogue` resolves for this row and its group."""
    if parent is None:
        approval = effective_approval(row)
        prompt = effective_prompt(row)
        weight_mode, default_weight = effective_weight(row)
        approval_from = proof_from = weight_from = ""
    else:
        approval = effective_approval(parent, row)
        prompt = effective_prompt(parent, row)
        weight_mode, default_weight = effective_weight(parent, row)
        approval_from = FROM_GROUP if row.requires_approval is None else SET_HERE
        proof_from = (
            FROM_GROUP
            if row.proof_mode == ParcelCategory.ProofMode.INHERIT
            else SET_HERE
        )
        if (
            row.proof_mode == ParcelCategory.ProofMode.OFF
            and effective_prompt(parent) is not None
        ):
            proof_from = "Set here. It turns off the group’s proof."
        weight_from = (
            FROM_GROUP
            if row.weight_mode == ParcelCategory.WeightMode.INHERIT
            else SET_HERE
        )

    if weight_mode != ParcelCategory.WeightMode.ENVELOPE:
        weight_label = "Weighed"
    elif default_weight is None:
        weight_label = "Counted as an envelope, usual weight"
    else:
        weight_label = f"Counted as an envelope, {default_weight:.2f} kg"

    return {
        "approval": bool(approval),
        "approval_label": "Staff approve" if approval else "Not needed",
        "approval_note": PROOF_MEANS_APPROVAL if prompt is not None else approval_from,
        "proof_required": prompt is not None,
        "proof_label": "Needed" if prompt is not None else "Not needed",
        "proof_note": proof_from,
        "prompt": prompt,
        "weight_mode": weight_mode,
        "weight_label": weight_label,
        "weight_note": weight_from,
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
    children: int,
    public: set[str],
    countries: dict[str, Country],
    may_manage: bool,
) -> dict:
    def _country_name(code: str) -> str:
        country = countries.get(code)
        if country is None:
            return f"{code} (not in the country catalogue)"
        return country.name if country.active else f"{country.name} (inactive)"

    blocks = [_country_name(code) for code in row.blocked_destination_countries or []]
    group_blocks = [
        _country_name(code)
        for code in sorted(set((parent and parent.blocked_destination_countries) or []))
    ]
    effective = _effective_summary(row, parent)
    envelope = effective["weight_mode"] == ParcelCategory.WeightMode.ENVELOPE
    is_group = parent is None and children > 0 and not envelope

    note = ""
    tone, mark = "", "close"
    if parent is not None and not parent.active:
        availability = "Off"
        note = "Switched on, but its group is off." if row.active else "Its group is off."
    elif not row.active:
        availability = "Off"
    elif is_group:
        availability, mark = "Group only", ""
    elif row.key in public:
        availability, tone, mark = "Offered", "ok", "done"
    else:
        availability = "Not offered"

    rules = []
    if envelope:
        rules.append(effective["weight_label"])
    elif (
        parent is not None
        and effective_weight(parent)[0] == ParcelCategory.WeightMode.ENVELOPE
    ):
        rules.append("Weighed, unlike its group")
    if blocks:
        rules.append("Not to " + ", ".join(blocks))
    if group_blocks:
        rules.append("The group blocks " + ", ".join(group_blocks) + ".")

    gate_note = ""
    if parent is not None:
        if effective["approval"]:
            if (
                row.requires_approval is None
                and row.proof_mode == ParcelCategory.ProofMode.INHERIT
            ):
                gate_note = "As its group"
        elif (
            row.proof_mode == ParcelCategory.ProofMode.OFF
            and effective_prompt(parent) is not None
        ):
            gate_note = "Turns off the group’s proof"

    return {
        "pk": row.pk,
        "key": row.key,
        "labels": category_labels(row),
        "icon": row.icon,
        "tile": CATEGORY_ICONS.get(row.key, "box"),
        "sort_order": row.sort_order,
        "active": bool(row.active),
        "parent_label": parent.label_en if parent else "",
        "children": children,
        "is_group": is_group,
        "availability": availability,
        "availability_note": note,
        "tone": tone,
        "mark": mark,
        "blocked": blocks + [name for name in group_blocks if name not in blocks],
        "rules": rules,
        "gate_note": gate_note,
        "effective": effective,
        "edit_url": _edit_url(row.pk) if may_manage else "",
    }


def _catalogue_groups(may_manage: bool) -> list[dict]:
    """Ordered roots and their children, disabled rows included, with availability."""

    rows = list(ParcelCategory.objects.order_by("sort_order", "key"))
    public: set[str] = set()
    for root, children in category_tree():
        public.add(root.key)
        public.update(child.key for child in children)
    countries = Country.objects.in_bulk()
    children_by_parent: dict[int, list[ParcelCategory]] = defaultdict(list)
    for row in rows:
        if row.parent_id is not None:
            children_by_parent[row.parent_id].append(row)
    shared = {"public": public, "countries": countries, "may_manage": may_manage}

    groups = []
    for root in rows:
        if root.parent_id is not None:
            continue
        children = children_by_parent.get(root.pk, [])
        presented = _present_row(root, None, children=len(children), **shared)
        if (
            presented["is_group"]
            and root.active
            and not any(child.key in public for child in children)
        ):
            presented["availability_note"] = "Nothing inside is offered."
        groups.append(
            {
                "root": presented,
                "children": [
                    _present_row(child, root, children=0, **shared)
                    for child in children
                ],
            }
        )
    return groups


def _rows_of(groups: list[dict]) -> list[dict]:
    return [row for group in groups for row in (group["root"], *group["children"])]


def catalogue(request):
    may_manage = has_all_admin_permissions(
        request.user, MANAGE_PERMISSION, VIEW_PERMISSION
    )
    groups = _catalogue_groups(may_manage)
    rows = _rows_of(groups)
    return _render_page(
        request,
        "admin/console/catalogue.html",
        {
            "title": "Parcel catalogue",
            "groups": groups,
            "catalogue_rows": rows,
            "proof_rows": [row for row in rows if row["effective"]["prompt"]],
            "total_count": len(rows),
            "may_manage": may_manage,
        },
    )


def _options(form, name: str, texts: dict[str, str]) -> list[dict]:
    """The radios of one choice with the sentence that goes under each."""
    return [
        {"radio": radio, "text": texts[radio.data["value"]]} for radio in form[name]
    ]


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
    presented = group = None
    if mode == "new":
        title = "Add a category"
        description = "It starts switched off. Turn it on when it is ready."
        form_action = "create"
        submit_label = "Add the category"
        back_url = _catalogue_url()
    else:
        title = row.label_en
        description = (
            "You enter a two-step code to save. If someone else changed this "
            "category meanwhile, nothing is saved."
        )
        form_action = "update"
        submit_label = "Save changes"
        back_url = f"{_catalogue_url()}#st-category-{row.pk}"
        rows = {entry["pk"]: entry for entry in _rows_of(_catalogue_groups(True))}
        presented = rows[row.pk]
        group = rows[parent.pk] if parent is not None else None

    if parent is None:
        inherit = {
            "approval": "Only for a category inside a group.",
            "proof": "Nothing is asked of the sender."
            if form.is_root
            else "The group’s rule. A category on its own asks for none.",
        }
    else:
        rules = _effective_summary(parent, None)
        name = parent.label_en
        inherit = {
            "approval": f"{name} needs approval."
            if rules["approval"]
            else f"{name} needs no approval.",
            "proof": f"{name} asks for a proof."
            if rules["proof_required"]
            else f"{name} asks for no proof.",
        }
        weighed = (
            "weighed"
            if rules["weight_mode"] != ParcelCategory.WeightMode.ENVELOPE
            else "counted as an envelope"
        )
        form.fields["weight_mode"].choices = (
            (ParcelCategory.WeightMode.INHERIT, f"Follow the group ({weighed})"),
            *WEIGHT_MODE_CHOICES[1:],
        )
    approval_options = (
        None
        if form.is_root
        else _options(
            form,
            "requires_approval",
            {
                "inherit": inherit["approval"],
                "on": APPROVAL_WORDS,
                "off": "It goes live as soon as it is paid.",
            },
        )
    )
    proof_options = _options(
        form,
        "proof_mode",
        {
            ParcelCategory.ProofMode.INHERIT: inherit["proof"],
            ParcelCategory.ProofMode.REQUIRED: (
                "A photo or a document, added before paying, for staff to look at. "
                "It always needs approval too."
            ),
            ParcelCategory.ProofMode.OFF: "Even if the group asks for one."
            if not form.is_root
            else "Nothing is asked, chosen here.",
        },
    )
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
            "presented": presented,
            "group": group,
            "approval_options": approval_options,
            "proof_options": proof_options,
            "form_action": form_action,
            "form_nonce": nonce,
            "expected_state": expected_state,
            "submit_label": submit_label,
            "back_url": back_url,
        },
        status=status,
    )


def _take_kept(request):
    kept = take_kept_form(request)
    if kept is not None:
        messages.info(request, "What you typed was kept. Check it, then save.")
    return kept


@catalogue_write_required
def catalogue_new(request):
    if request.method == "GET":
        if (refused := require_fresh_two_step(request, request.path)) is not None:
            return refused
        form = CategoryCreateForm(_take_kept(request))
        return _render_form(
            request, form, mode="new", nonce=_issue_nonce(request), expected_state=""
        )
    if request.method != "POST":
        return HttpResponseNotAllowed(["GET", "POST"])
    if not _consume_nonce(request, request.POST.get("form_nonce", "")):
        messages.error(request, FORM_EXPIRED)
        return redirect("admin_console:catalogue-new")
    keep = tuple(CategoryCreateForm.base_fields)
    if (
        refused := require_fresh_two_step(request, request.path, keep=keep)
    ) is not None:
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
                    "A category with this stored name already exists. "
                    "Stored names are for good.",
                )
                outcome = ("invalid", None)
            elif parent is not None and parent.parent_id is not None:
                form.add_error("parent", "The group must be a category on its own.")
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
    messages.success(request, f"“{row.label_en}” was added.")
    return redirect(f"{_catalogue_url()}#st-category-{row.pk}")


@catalogue_write_required
def catalogue_edit(request, pk: int):
    if request.method == "GET":
        row = get_object_or_404(ParcelCategory, pk=pk)
        if (refused := require_fresh_two_step(request, request.path)) is not None:
            return refused
        parent = row.parent
        kept = _take_kept(request)
        form = CategoryEditForm(
            kept,
            initial=_form_initial(row),
            current_icon=row.icon,
            selected_countries=row.blocked_destination_countries or (),
            is_root=row.parent_id is None,
        )
        return _render_form(
            request,
            form,
            mode="edit",
            row=row,
            parent=parent,
            nonce=_issue_nonce(request),
            # The token from before the code ran out still refuses a stale save.
            expected_state=(
                _edit_token(row, parent)
                if kept is None
                else kept.get("expected_state", "")
            ),
        )
    if request.method != "POST":
        return HttpResponseNotAllowed(["GET", "POST"])
    back = _edit_url(pk)
    if not _consume_nonce(request, request.POST.get("form_nonce", "")):
        messages.error(request, FORM_EXPIRED)
        return redirect(back)
    keep = (*CategoryEditForm.base_fields, "expected_state")
    if (
        refused := require_fresh_two_step(request, request.path, keep=keep)
    ) is not None:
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
        row_fields = {field: getattr(row, field) for field in STATE_FIELDS}
        current_token = _edit_token(row, locked_parent)
        form = CategoryEditForm(
            request.POST,
            current_icon=row.icon,
            selected_countries=row.blocked_destination_countries or (),
            is_root=row.parent_id is None,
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
            after_preview = _state_from_fields({**row_fields, **values})
            if after_preview == before:
                outcome = ("noop", None, None)
            else:
                raw_before = {field: getattr(row, field) for field in values}
                try:
                    with transaction.atomic():
                        for field, value in values.items():
                            setattr(row, field, value)
                        row.save()
                except (ValidationError, IntegrityError) as exc:
                    for field, value in raw_before.items():
                        setattr(row, field, value)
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
            request, "Nothing changed. The category already has those values."
        )
        return redirect(back)
    messages.success(request, f"“{saved.label_en}” was saved.")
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
