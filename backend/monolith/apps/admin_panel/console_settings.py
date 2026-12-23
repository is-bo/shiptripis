"""Business settings: one page a subject, its price example and its earlier versions.

Reads only. Saving stays in `console_views.business_settings`.
"""

from __future__ import annotations

from dataclasses import replace
from decimal import Decimal

from apps.admin_helper.policy import AdminHelperPolicy, InvalidAdminHelperPolicy
from apps.boosts.services import calculate_boost_reward
from apps.core.admin_display import format_eur
from apps.core.business_settings import calculate_offer_economics
from apps.core.marketplace_policy import InvalidMarketplacePolicy, MarketplacePolicy
from apps.core.models import BusinessSettingsVersion
from apps.core.phase4_policy import Phase4Policy
from apps.core.policy_display import policy_rows
from apps.core.retention_policy import InvalidRetentionPolicy, parse_retention_days
from apps.finance.money import FX_RATE_SCALE, convert_eur_cents, format_rate

from .models import AdminAuditLog

#: ``?section=`` and the words of its line in the list at the left.
SECTIONS = {
    "pricing": "Pricing",
    "boost": "Boost",
    "rate": "Exchange rate",
    "providers": "Payments and payouts",
    "marketplace": "Marketplace",
    "retention": "Data retention",
    "helper": "AI helper",
    "all": "All rules",
}

#: The page each form is on, so a save or a refusal shows it again.
SECTION_OF_ACTION = {
    "pricing": "pricing",
    "boost_economics": "boost",
    "fx": "rate",
    "providers": "providers",
    "payout": "providers",
    "marketplace": "marketplace",
    "retention": "retention",
    "admin_helper": "helper",
}

#: Every stored rule a page names: ``path: (words, unit)``.
SETTING_WORDS = {
    "commission_rate_bps": ("Wassla fee", "percent"),
    "pricing.global_floor_cents": ("Lowest traveler reward", "euro"),
    "pricing.weight_rate_cents_per_kg": ("Weight rate per kg", "euro"),
    "pricing.volumetric_divisor": ("Size counted as weight", "cm³"),
    "pricing.recommendation_multiplier_bps": ("Suggested price", "percent"),
    "boost.enabled": ("Boosts", "switch"),
    "boost.commission_rate_bps": ("Boost fee", "percent"),
    "boost.minimum_intent_eur_cents": ("Smallest boost", "euro"),
    "boost.maximum_intent_eur_cents": ("Largest boost", "euro"),
    "payments.chargily.eur_dzd_rate_micros": ("Dinars for 1 euro", "dzd"),
    "payments.providers.stripe_enabled": ("Stripe", "switch"),
    "payments.providers.chargily_enabled": ("Chargily", "switch"),
    "payments.chargily.new_checkouts_enabled": ("New Chargily payments", "switch"),
    "payments.providers.mock_enabled": ("Practice payments, tests only", "switch"),
    "payments.payout.manual_eur_enabled": ("Euro payouts by hand", "switch"),
    "payments.payout.auto_stripe_enabled": ("Automatic Stripe payouts", "switch"),
    "marketplace.discovery.listings_enabled": ("Trips and parcels on Home", "switch"),
    "marketplace.discovery.profiles_enabled": ("Public profiles", "switch"),
    "marketplace.discovery.interest_daily_cap": ("“I can carry this” a day", ""),
    "marketplace.discovery.trip_fit_alerts_enabled": ("Alerts for a parcel that fits", "switch"),
    "marketplace.discovery.trip_fit_max_travelers": ("Travelers told about one parcel", ""),
    "marketplace.discovery.trip_fit_daily_cap": ("Alerts per traveler a day", ""),
    "marketplace.sea_legs_enabled": ("Trips by sea", "switch"),
    "marketplace.support_chat_enabled": ("Wassla Support chat", "switch"),
    "marketplace.minimum_android_build": ("Oldest Android build that still works", ""),
    "marketplace.offers.response_deadline_enabled": ("Time limit on a request to carry", "switch"),
    "marketplace.offers.response_hours": ("Time to answer", "hour"),
    "marketplace.offers.reminder_before_hours": ("Reminder before the limit", "hour"),
    "retention_days.delivery_media": ("Delivery photos", "day"),
    "retention_days.chat": ("Messages", "day"),
    "retention_days.payment_evidence": ("Payment evidence", "day"),
    "retention_days.contacts": ("Contact details", "day"),
    "admin_helper.enabled": ("AI helper", "switch"),
    "admin_helper.read_key_hours": ("A read key lasts", "hour"),
    "admin_helper.change_key_minutes": ("A change key lasts", "minute"),
    "admin_helper.prepared_action_valid_hours": ("A prepared change waits", "hour"),
    "admin_helper.requests_per_minute": ("Calls one key may make a minute", ""),
    "handover.delivery_code_buffer_seconds": ("Delivery code opens after pickup", "second"),
    "payments.payout.protection_window_seconds": ("Payout waits after delivery", "second"),
    "reservation.payment_grace_seconds": ("Time to pay after a request is accepted", "second"),
    "payments.checkout.attempt_ttl_seconds": ("A payment page stays open", "second"),
    "payments.guest.link_ttl_seconds": ("A payment link for a guest works", "second"),
    "cancellation.sender_free_cutoff_seconds": ("A sender cancels for free until", "second"),
    "cancellation.sender_late_compensation_bps": ("Late cancelling, share", "percent"),
    "cancellation.sender_late_compensation_cap_eur_cents": ("Late cancelling, at most", "euro"),
    "ratings.review_window_seconds": ("Time to rate each other", "second"),
    "disputes.max_evidence_items": ("Files in one dispute, at most", ""),
}

#: The rules whose changes a section lists. Pricing is the front page: it lists all.
_SECTION_PATHS = {
    "pricing": ("",),
    "boost": ("boost.",),
    "rate": ("payments.chargily.eur_dzd_rate_micros",),
    "providers": (
        "payments.providers.",
        "payments.chargily.new_checkouts_enabled",
        "payments.payout.manual_eur_enabled",
        "payments.payout.auto_stripe_enabled",
    ),
    "marketplace": ("marketplace.",),
    "retention": ("retention_days.",),
    "helper": ("admin_helper.",),
}

EXAMPLE_REWARD_CENTS = 3_000
EXAMPLE_BOOST_CENTS = 1_000


def peek(policy, path: str):
    """The stored value at a dotted path; a revision may not carry it, then None."""

    node = policy
    for part in path.split("."):
        if not isinstance(node, dict) or part not in node:
            return None
        node = node[part]
    return node


def percent_label(bps) -> str:
    """Basis points as the percentage a person reads: 2500 is "25%"."""

    return f"{Decimal(bps) / 100:.2f}".rstrip("0").rstrip(".") + "%"


def _count(number: int, unit: str) -> str:
    return f"{number:,} {unit}{'' if number == 1 else 's'}"


def _duration(seconds: int) -> str:
    # Days only from a week on: the product says "48 hours", never "2 days".
    if seconds % 86_400 == 0 and seconds >= 7 * 86_400:
        return _count(seconds // 86_400, "day")
    if seconds % 3_600 == 0 and seconds >= 3_600:
        return _count(seconds // 3_600, "hour")
    if seconds % 60 == 0 and seconds >= 60:
        return _count(seconds // 60, "minute")
    return _count(seconds, "second")


def _value_words(unit: str, value) -> str:
    if value is None:
        return "not set"
    if unit == "switch":
        return "on" if value else "off"
    if unit == "percent":
        return percent_label(value)
    if unit == "euro":
        return format_eur(value)
    if unit == "dzd":
        return f"{format_rate(value)} DZD"
    if unit == "second":
        return _duration(value)
    if unit == "cm³":
        return f"{value:,} cm³"
    if unit:
        return _count(value, unit)
    return f"{value:,}"


# ---------------------------------------------------------------------------
# The price example: the server's own pricing functions, never a second formula
# ---------------------------------------------------------------------------


def _fee_card(version: BusinessSettingsVersion) -> dict:
    money = calculate_offer_economics(EXAMPLE_REWARD_CENTS, version)
    return {
        "lines": (
            ("Traveler receives", format_eur(money["traveler_reward_minor"])),
            (
                f"Wassla fee, {percent_label(money['commission_rate_bps'])}",
                format_eur(money["platform_fee_minor"]),
            ),
        ),
        "total": ("Sender pays", format_eur(money["sender_total_minor"])),
    }


def _boost_card(policy: Phase4Policy) -> dict:
    boost = calculate_boost_reward(amount_eur_cents=EXAMPLE_BOOST_CENTS, policy=policy)
    return {
        "lines": (
            ("Boost, all of it for the traveler", format_eur(boost.amount_eur_cents)),
            (
                f"Wassla fee, {percent_label(boost.commission_rate_bps)}",
                format_eur(boost.platform_fee_eur_cents),
            ),
        ),
        "total": ("Sender adds", format_eur(boost.sender_cost_eur_cents)),
    }


def _dinar_card(sender_total_cents: int, rate_micros: int) -> dict:
    dinars = convert_eur_cents(sender_total_cents, to_currency="DZD", rate_micros=rate_micros)
    return {
        "lines": (
            ("Sender pays", format_eur(sender_total_cents)),
            ("1 euro", f"{format_rate(rate_micros)} DZD"),
        ),
        "total": ("Charged in dinars", f"{dinars:,} DZD"),
    }


def _typed(form, name: str):
    """What was typed, once the form has accepted that one field."""

    if not form.is_bound or name in form.errors:
        return None
    return form.cleaned_data.get(name)


def price_example(section: str, active: BusinessSettingsVersion, form) -> dict:
    """Two cards: the rules in use, and the value typed (None until it was checked)."""

    after = None
    if section == "pricing":
        title = f"What a {format_eur(EXAMPLE_REWARD_CENTS)} parcel costs"
        now = _fee_card(active)
        if (typed := _typed(form, "commission_percent")) is not None:
            after = _fee_card(BusinessSettingsVersion(commission_rate_bps=int(typed * 100)))
    elif section == "boost":
        title = f"What a {format_eur(EXAMPLE_BOOST_CENTS)} boost costs"
        policy = Phase4Policy.from_settings(active)
        now = _boost_card(policy)
        if (typed := _typed(form, "boost_commission_percent")) is not None:
            boost = replace(policy.boost, commission_rate_bps=int(typed * 100))
            after = _boost_card(replace(policy, boost=boost))
    else:
        total = calculate_offer_economics(EXAMPLE_REWARD_CENTS, active)["sender_total_minor"]
        title = f"What a {format_eur(total)} parcel costs in dinars"
        now = _dinar_card(total, peek(active.policy, "payments.chargily.eur_dzd_rate_micros"))
        if (typed := _typed(form, "eur_dzd_rate")) is not None:
            after = _dinar_card(total, int(typed * FX_RATE_SCALE))
    return {"title": title, "cards": (("Now", now), ("After you save", after))}


# ---------------------------------------------------------------------------
# Earlier versions
# ---------------------------------------------------------------------------


def _effective(version: BusinessSettingsVersion) -> dict:
    """Each named rule as the server reads it: an absent key is its default."""

    values = {path: peek(version.policy, path) for path in SETTING_WORDS}
    values["commission_rate_bps"] = version.commission_rate_bps
    if values["payments.payout.manual_eur_enabled"] is None:
        values["payments.payout.manual_eur_enabled"] = True
    readers = {
        "marketplace": (MarketplacePolicy.from_settings, InvalidMarketplacePolicy),
        "admin_helper": (AdminHelperPolicy.from_settings, InvalidAdminHelperPolicy),
        "retention_days": (lambda v: parse_retention_days(v.policy), InvalidRetentionPolicy),
    }
    for section, (read, invalid) in readers.items():
        try:
            parsed = read(version)
        except invalid:
            continue  # the stored values stand
        for path in SETTING_WORDS:
            head, _, rest = path.partition(".")
            if head != section:
                continue
            node = parsed
            for part in rest.split("."):
                node = node[part] if isinstance(node, dict) else getattr(node, part)
            values[path] = node
    return values


def _leaves(node, prefix: str = "") -> dict:
    if not isinstance(node, dict):
        return {prefix[:-1]: node}
    found = {}
    for key, value in node.items():
        found.update(_leaves(value, f"{prefix}{key}."))
    return found


def _change(path: str, old, new) -> str:
    words, unit = SETTING_WORDS[path]
    if old is None:  # a rule that did not exist before this version
        return f"{words} set to {_value_words(unit, new)}"
    if unit == "switch":
        return f"{words}: {_value_words(unit, old)} to {_value_words(unit, new)}"
    if unit in ("day", "hour", "minute"):
        return f"{words} {old:,} to {_value_words(unit, new)}"
    return f"{words} {_value_words(unit, old)} to {_value_words(unit, new)}"


def _changes(section: str, older, newer) -> list[str]:
    before, after = _effective(older), _effective(newer)
    lines = [
        _change(path, before[path], after[path])
        for path in SETTING_WORDS
        if path.startswith(_SECTION_PATHS[section]) and before[path] != after[path]
    ]
    if section == "pricing":
        # A rule no page names (written through the API) still counts as a change.
        old, new = _leaves(older.policy), _leaves(newer.policy)
        other = sum(
            old.get(path) != new.get(path)
            for path in old.keys() | new.keys()
            if path not in SETTING_WORDS
        )
        if older.pricing_version != newer.pricing_version:
            other += 1
        if other:
            lines.append(f"{other} other rule{'' if other == 1 else 's'}")
    return lines


def earlier_versions(section: str, *, may_see_reasons: bool, limit: int = 10) -> list[dict]:
    """The versions that changed this section's rules, newest first.

    Who and when come from the version record. The reason is audit data, so it is
    read only for a role that may read the audit log.
    """

    versions = list(
        BusinessSettingsVersion.objects.filter(activated_at__isnull=False)
        .select_related("created_by")
        .order_by("activated_at", "pk")
    )
    rows = []
    for index in range(len(versions) - 1, 0, -1):
        newer = versions[index]
        changes = _changes(section, versions[index - 1], newer)
        if not changes:
            continue
        author = newer.created_by
        rows.append(
            {
                "pk": newer.pk,
                "version": newer.version,
                "in_use": newer.status == BusinessSettingsVersion.Status.ACTIVE,
                "changes": changes,
                "who": (author.full_name or author.email) if author else "The system",
                "when": newer.activated_at,
                "reason": "",
            }
        )
        if len(rows) == limit:
            break
    if may_see_reasons:
        reasons = dict(
            AdminAuditLog.objects.filter(
                action="settings.version_created",
                target_type=BusinessSettingsVersion._meta.label_lower,
                target_id__in=[str(row["pk"]) for row in rows],
            ).values_list("target_id", "reason")
        )
        for row in rows:
            row["reason"] = reasons.get(str(row["pk"]), "")
    return rows


# ---------------------------------------------------------------------------
# All rules
# ---------------------------------------------------------------------------


def all_rules(version: BusinessSettingsVersion) -> dict:
    """The rules in use in plain words, and each one's stored name and value."""

    values = _effective(version)

    def line(path, words=""):
        label, unit = SETTING_WORDS[path]
        value = values[path]
        if unit == "switch" and value is not None:
            tone = ("bad" if path.endswith("mock_enabled") else "ok") if value else ""
            return {"label": words or label, "value": "On" if value else "Off", "tone": tone,
                    "switch": True}
        return {"label": words or label, "value": _value_words(unit, value)}

    def join(label, first, second, between):
        return {
            "label": label,
            "value": f"{line(first)['value']}{between}{line(second)['value']}",
        }

    cutoff = line("cancellation.sender_free_cutoff_seconds")
    cutoff["value"] += " before pickup"
    groups = (
        ("Prices", "pricing", "", (
            (
                line("commission_rate_bps"),
                line("pricing.global_floor_cents"),
                line("boost.commission_rate_bps"),
            ),
            (
                join("Smallest and largest boost", "boost.minimum_intent_eur_cents",
                     "boost.maximum_intent_eur_cents", " to "),
                line("boost.enabled"),
                line("payments.chargily.eur_dzd_rate_micros",
                     "Dinars for 1 euro, card payments"),
            ),
        )),
        ("Delivery and protection", "",
         ("Copied into each delivery when it is agreed. A change never rewrites a delivery "
          "that is under way."), (
            (
                line("handover.delivery_code_buffer_seconds"),
                line("payments.payout.protection_window_seconds"),
            ),
            (line("disputes.max_evidence_items"), line("ratings.review_window_seconds")),
        )),
        ("Cancelling", "", "", (
            (cutoff,),
            (
                join("After that, the traveler receives",
                     "cancellation.sender_late_compensation_bps",
                     "cancellation.sender_late_compensation_cap_eur_cents", ", at most "),
            ),
        )),
        ("Paying", "providers", "", (
            (
                line("reservation.payment_grace_seconds"),
                line("payments.checkout.attempt_ttl_seconds"),
                line("payments.guest.link_ttl_seconds"),
                line("payments.providers.stripe_enabled"),
            ),
            (
                line("payments.providers.chargily_enabled"),
                line("payments.payout.auto_stripe_enabled"),
                line("payments.providers.mock_enabled"),
            ),
        )),
    )

    def stored(path):
        value = (
            version.commission_rate_bps
            if path == "commission_rate_bps"
            else peek(version.policy, path)
        )
        if isinstance(value, bool):
            return "true" if value else "false"
        return "not set" if value is None else f"{value:,}"

    return {
        "groups": [
            {"title": title, "change": change, "note": note, "columns": columns}
            for title, change, note, columns in groups
        ],
        "technical": [
            {"label": SETTING_WORDS[row.source][0], "name": row.source, "value": stored(row.source)}
            for row in policy_rows(version.policy, commission_rate_bps=version.commission_rate_bps)
        ],
    }
