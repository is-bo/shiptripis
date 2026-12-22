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
    ("inherit", "Follow the parent"),
    ("on", "On — staff approve before publishing"),
    ("off", "Off — no approval needed"),
)
APPROVAL_CHOICES_ROOT = (
    ("on", "On — staff approve before publishing"),
    ("off", "Off — no approval needed"),
)
PROOF_MODE_CHOICES = (
    (ParcelCategory.ProofMode.INHERIT, "Follow the parent"),
    (ParcelCategory.ProofMode.OFF, "Off — no proof"),
    (ParcelCategory.ProofMode.REQUIRED, "Proof required"),
)
PROOF_MODE_CHOICES_ROOT = (
    (ParcelCategory.ProofMode.INHERIT, "Default (off)"),
    (ParcelCategory.ProofMode.OFF, "Off — no proof"),
    (ParcelCategory.ProofMode.REQUIRED, "Proof required"),
)
WEIGHT_MODE_CHOICES = (
    (ParcelCategory.WeightMode.INHERIT, "Follow the parent"),
    (ParcelCategory.WeightMode.ACTUAL, "Actual weight"),
    (ParcelCategory.WeightMode.ENVELOPE, "Envelope"),
)
WEIGHT_MODE_CHOICES_ROOT = (
    (ParcelCategory.WeightMode.INHERIT, "Default (actual weight)"),
    (ParcelCategory.WeightMode.ACTUAL, "Actual weight"),
    (ParcelCategory.WeightMode.ENVELOPE, "Envelope"),
)

APPROVAL_HELP = (
    "On means staff approve parcels in this category before they go live. "
    "A required proof always needs approval."
)
APPROVAL_HELP_CHILD = (
    f"{APPROVAL_HELP} A child can follow its parent. "
    "A top-level category chooses On or Off."
)
PROOF_HELP = "A photo or document the sender adds for staff review."
PROOF_HELP_CHILD = (
    f"{PROOF_HELP} Follow the parent uses its parent's rule. Off cancels the "
    "parent's proof. Required asks the sender to add one."
)
PROOF_HELP_ROOT = f"{PROOF_HELP} The standard default means no proof."
PROOF_HELP_CREATE = (
    f"{PROOF_HELP} A child follows its parent's rule. A top-level category "
    "uses the standard default of no proof. Required asks the sender to add one."
)
WEIGHT_HELP = (
    "Actual weight uses the combined weight of this product line. "
    "An envelope counts once per parcel."
)
WEIGHT_HELP_CHILD = f"{WEIGHT_HELP} Follow the parent uses its parent's rule."
WEIGHT_HELP_ROOT = f"{WEIGHT_HELP} The standard default is actual weight."
WEIGHT_HELP_CREATE = (
    f"{WEIGHT_HELP} A child follows its parent's rule. A top-level category "
    "uses actual weight."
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


class CountrySwitchSelect(forms.CheckboxSelectMultiple):
    """One switch per country; attrs stay on each input, not on the wrapper."""

    def create_option(
        self, name, value, label, selected, index, subindex=None, attrs=None
    ):
        option = super().create_option(
            name, value, label, selected, index, subindex=subindex, attrs=attrs
        )
        option["attrs"]["class"] = "st-cat-switch-input"
        option["attrs"]["role"] = "switch"
        return option


class ApprovalSwitch(forms.CheckboxInput):
    """On/off switch with a hidden off fallback for a required choice field.

    Missing or unknown submitted values still fail the field's own validation.
    """

    def __init__(self, attrs=None):
        super().__init__(
            {"class": "st-cat-switch-input", "role": "switch", **(attrs or {})},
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
        widget=CountrySwitchSelect,
        help_text=(
            "Destinations this category may not be delivered to. Inactive countries "
            "and existing blocks stay listed so nothing is lost. A child also "
            "inherits every block from its parent."
        ),
    )
    active = forms.BooleanField(
        required=False,
        label="Active — offered to senders",
        widget=forms.CheckboxInput(
            attrs={"class": "st-cat-switch-input", "role": "switch"}
        ),
        help_text=(
            "Off hides this category and its children from new parcels. A child "
            "cannot be offered while its parent is off. Existing parcels and paid "
            "deliveries are not changed."
        ),
    )
    requires_approval = forms.ChoiceField(
        choices=APPROVAL_CHOICES_CHILD,
        label="Approval before publishing",
        widget=forms.RadioSelect,
        help_text=APPROVAL_HELP_CHILD,
    )
    proof_mode = forms.ChoiceField(
        choices=PROOF_MODE_CHOICES,
        label="Proof rule",
        help_text=PROOF_HELP_CHILD,
    )
    proof_prompt_en = forms.CharField(
        max_length=240,
        required=False,
        label="Proof instruction (English)",
        widget=forms.Textarea(attrs={"rows": 2, "lang": "en"}),
    )
    proof_prompt_fr = forms.CharField(
        max_length=240,
        required=False,
        label="Proof instruction (French)",
        widget=forms.Textarea(attrs={"rows": 2, "lang": "fr"}),
    )
    proof_prompt_ar = forms.CharField(
        max_length=240,
        required=False,
        label="Proof instruction (Arabic)",
        widget=forms.Textarea(attrs={"rows": 2, "dir": "rtl", "lang": "ar"}),
    )
    weight_mode = forms.ChoiceField(
        choices=WEIGHT_MODE_CHOICES,
        label="Weight rule",
        help_text=WEIGHT_HELP_CHILD,
    )
    default_weight_kg = forms.DecimalField(
        required=False,
        min_value=Decimal("0.01"),
        max_value=Decimal("100.00"),
        max_digits=5,
        decimal_places=2,
        label="Default envelope weight (kg)",
        help_text=(
            "Only used with Envelope. Enter 0.01 to 100.00 kg, or leave empty to "
            "use the marketplace default."
        ),
    )
    reason = forms.CharField(
        max_length=500,
        label="Reason",
        widget=forms.Textarea(attrs={"rows": 3}),
        help_text="Recorded in the audit log.",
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
            approval.help_text = APPROVAL_HELP
            self.fields["proof_mode"].choices = PROOF_MODE_CHOICES_ROOT
            self.fields["proof_mode"].help_text = PROOF_HELP_ROOT
            self.fields["weight_mode"].choices = WEIGHT_MODE_CHOICES_ROOT
            self.fields["weight_mode"].help_text = WEIGHT_HELP_ROOT
        else:
            approval.choices = APPROVAL_CHOICES_CHILD
            approval.help_text = APPROVAL_HELP_CHILD
            self.fields["proof_mode"].help_text = PROOF_HELP_CHILD
            self.fields["weight_mode"].help_text = WEIGHT_HELP_CHILD

    def _is_root(self, cleaned: dict) -> bool:
        return self.is_root

    def clean(self):
        cleaned = super().clean()
        approval = cleaned.get("requires_approval")
        if approval == "inherit":
            if self._is_root(cleaned):
                self.add_error(
                    "requires_approval",
                    "A top-level category has no parent to follow. Choose On or Off.",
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
                    self.add_error(
                        field, "Write the proof instruction in this language."
                    )
        elif proof_mode in (
            ParcelCategory.ProofMode.INHERIT,
            ParcelCategory.ProofMode.OFF,
        ):
            for lang, value in prompts.items():
                if value:
                    self.add_error(
                        f"proof_prompt_{lang}",
                        "Proof instructions are only allowed when proof is required.",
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
                "A default weight is only allowed when the weight rule is Envelope.",
            )
        return cleaned


class CategoryCreateForm(CategoryBaseForm):
    key = forms.CharField(
        max_length=32,
        label="Key",
        validators=[category_key_validator],
        help_text=(
            "Lowercase letters, digits and underscores. The key is permanent and "
            "existing parcels keep it."
        ),
    )
    parent = forms.ModelChoiceField(
        queryset=ParcelCategory.objects.none(),
        required=False,
        label="Parent category",
        empty_label="Top level",
        help_text=(
            "Choose a top-level category to make this a child. The parent cannot "
            "change after creation. A child cannot be offered while its parent is "
            "off and inherits its parent's blocked destinations."
        ),
    )

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields["parent"].queryset = ParcelCategory.objects.filter(
            parent__isnull=True
        ).order_by("sort_order", "key")
        self.fields["proof_mode"].help_text = PROOF_HELP_CREATE
        self.fields["weight_mode"].help_text = WEIGHT_HELP_CREATE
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


def _effective_summary(row: ParcelCategory, parent: ParcelCategory | None) -> dict:
    """What `apps.parcels.catalogue` resolves for this row and its parent."""
    if parent is None:
        approval = effective_approval(row)
        prompt = effective_prompt(row)
        weight_mode, default_weight = effective_weight(row)
        parent_approval = None
        parent_prompt = None
        parent_weight = (None, None)
    else:
        approval = effective_approval(parent, row)
        prompt = effective_prompt(parent, row)
        weight_mode, default_weight = effective_weight(parent, row)
        parent_approval = effective_approval(parent)
        parent_prompt = effective_prompt(parent)
        parent_weight = effective_weight(parent)

    if prompt is not None:
        approval_note = "A required proof always needs approval."
    elif parent is not None and row.requires_approval is None:
        approval_note = f"Follows parent “{parent.key}”."
    elif (
        parent is not None
        and row.requires_approval is not None
        and parent_approval != approval
    ):
        approval_note = "Set here, replacing the parent's setting."
    else:
        approval_note = ""

    if prompt is not None:
        proof_note = (
            f"Follows parent “{parent.key}”."
            if parent is not None
            and row.proof_mode == ParcelCategory.ProofMode.INHERIT
            else ""
        )
    elif (
        parent is not None
        and row.proof_mode == ParcelCategory.ProofMode.OFF
        and parent_prompt is not None
    ):
        proof_note = "Turns off the parent's proof for this category."
    elif parent is not None and row.proof_mode == ParcelCategory.ProofMode.INHERIT:
        proof_note = f"Follows parent “{parent.key}”."
    else:
        proof_note = ""

    if parent is not None and row.weight_mode == ParcelCategory.WeightMode.INHERIT:
        weight_note = f"Follows parent “{parent.key}”."
    elif parent is not None and (weight_mode, default_weight) != parent_weight:
        weight_note = "Set here, replacing the parent's rule."
    else:
        weight_note = ""

    if weight_mode == ParcelCategory.WeightMode.ENVELOPE:
        if default_weight is None:
            weight_label = "Envelope — marketplace default weight"
        else:
            weight_label = f"Envelope — {default_weight:.2f} kg default"
        weight_tone = "info"
    else:
        weight_label = "Actual weight"
        weight_tone = "mute"

    return {
        "approval": bool(approval),
        "approval_label": "Needs staff approval" if approval else "No approval needed",
        "approval_note": approval_note,
        "approval_tone": "wait" if approval else "mute",
        "proof_required": prompt is not None,
        "proof_label": "Proof required" if prompt is not None else "No proof required",
        "proof_note": proof_note,
        "proof_tone": "wait" if prompt is not None else "mute",
        "prompt": prompt,
        "weight_mode": weight_mode,
        "weight_label": weight_label,
        "weight_note": weight_note,
        "weight_tone": weight_tone,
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
    effective_active = bool(row.active) and (bool(parent.active) if parent else True)
    effective = _effective_summary(row, parent)
    envelope_root = (
        parent is None
        and effective["weight_mode"] == ParcelCategory.WeightMode.ENVELOPE
    )
    is_group = parent is None and has_children and not envelope_root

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
        if effective["approval"]:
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
        "is_child": parent is not None,
        "is_group": is_group,
        "availability": availability,
        "availability_tone": tone,
        "block_chips": [_block_label(code) for code in blocks],
        "inherited_blocks": inherited_blocks,
        "inherited_notes": inherited_notes,
        "effective": effective,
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


def _parent_summary(parent: ParcelCategory | None) -> dict | None:
    if parent is None:
        return None
    return {
        "key": parent.key,
        "active": bool(parent.active),
        "blocked": list(parent.blocked_destination_countries or []),
        "effective": _effective_summary(parent, None),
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
            "Add a top-level category, or a child under an existing top-level "
            "category. The key and parent cannot change once saved."
        )
        form_action = "create"
        submit_label = "Add category"
        back_url = _catalogue_url()
    else:
        title = f"Edit {row.label_en}"
        description = (
            "Change this category. Every change needs a reason and a two-step "
            "code, and is recorded in the audit log."
        )
        form_action = "update"
        submit_label = "Save changes"
        back_url = f"{_catalogue_url()}#st-category-{row.pk}"
    effective = _effective_summary(row, parent) if row is not None else None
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
            "parent_summary": _parent_summary(parent),
            "effective": effective,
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
