"""Directional, versioned rules for new commercial commitments.

The catalogue supplies the countries. Never use a phone locale, coordinates
or a payer's currency to infer a border or assume the reverse trip is allowed.
"""

import hashlib
import json
from decimal import Decimal

from django.conf import settings
from django.db.models import Exists, OuterRef, Q
from django.utils import timezone

from apps.core.business_settings import (
    NoActiveBusinessSettings,
    get_active_business_settings,
)
from apps.parcels.models import ParcelRequest
from apps.trips.models import JourneyLeg


class RouteRefused(ValueError):
    pass


def _positive(value):
    return type(value) is int and 0 < value <= 9_007_199_254_740_991


def _text(value):
    return isinstance(value, str) and bool(value.strip()) and len(value) <= 2000


def _translations(labels):
    return isinstance(labels, dict) and all(
        _text(labels.get(lang)) for lang in ("en", "fr", "ar")
    )


def _subset(items, choices):
    return (
        isinstance(items, list)
        and bool(items)
        and all(isinstance(item, str) and item in choices for item in items)
        and len(items) == len(set(items))
    )


def _catalogue():
    try:
        policy = get_active_business_settings().policy
    except NoActiveBusinessSettings:
        return {}
    return policy.get("commercial_routes") if isinstance(policy, dict) else None


def _rule(catalogue, origin, destination):
    if not origin or not destination or not isinstance(catalogue, dict):
        return None
    return _parse(f"{origin.country_id}>{destination.country_id}", catalogue)


def _parse(key, catalogue):
    raw = catalogue.get(key)
    if not isinstance(raw, dict) or raw.get("enabled") is not True:
        return None
    documents = raw.get("documents")
    if (
        not _text(raw.get("revision"))
        or not _subset(raw.get("modes"), JourneyLeg.Mode.values)
        or not _subset(raw.get("categories"), ParcelRequest.ItemType.values)
        or not _positive(raw.get("max_weight_g"))
        or not _positive(raw.get("max_value_eur_cents"))
        or not _translations(raw.get("instructions"))
        or not isinstance(documents, dict)
        or not all(
            _text(name) and _translations(label) for name, label in documents.items()
        )
    ):
        return None
    claims = raw.get("claims")
    if claims is not None and (
        not isinstance(claims, dict)
        or not _positive(claims.get("max_eur_cents"))
        or not _positive(claims.get("report_hours"))
        or not _positive(claims.get("escalate_eur_cents"))
        or claims["escalate_eur_cents"] > claims["max_eur_cents"]
        or claims["max_eur_cents"] > raw["max_value_eur_cents"]
    ):
        return None
    return {
        "direction": key,
        **{
            k: raw[k]
            for k in (
                "revision",
                "modes",
                "categories",
                "max_weight_g",
                "max_value_eur_cents",
                "documents",
                "instructions",
            )
        },
        "claims": claims,
    }


def _token(rule):
    return hashlib.sha256(json.dumps(rule, sort_keys=True).encode()).hexdigest()


def preview(origin, destination):
    rule = _rule(_catalogue(), origin, destination)
    if not rule:
        return {"available": False}
    return {**rule, "available": True, "token": _token(rule)}


def _within(rule, category, weight, value):
    return (
        category in rule["categories"]
        and weight is not None
        and 0 < Decimal(weight) * 1000 <= rule["max_weight_g"]
        and _positive(value)
        and value <= rule["max_value_eur_cents"]
    )


def accept(*, origin, destination, category, weight, value, assent):
    if not settings.COMMERCIAL_ROUTES_ENABLED:
        if assent is not None:
            raise RouteRefused("Refresh the request before posting.")
        return {}
    rule = _rule(_catalogue(), origin, destination)
    if not rule or not _within(rule, category, weight, value):
        raise RouteRefused("This parcel is outside the current route limits.")
    if not isinstance(assent, dict) or assent.get("token") != _token(rule):
        raise RouteRefused("Review the current customs and transport requirements.")
    documents = assent.get("documents")
    if not isinstance(documents, list) or documents != sorted(rule["documents"]):
        raise RouteRefused("Confirm each required document before posting.")
    return {
        "rule": rule,
        "accepted_at": timezone.now().isoformat(),
        "documents": documents,
    }


def journey_allowed(legs, *, catalogue=None):
    if not settings.COMMERCIAL_ROUTES_ENABLED:
        return True
    if not legs:
        return False
    if catalogue is None:
        catalogue = _catalogue()
    through = _rule(catalogue, legs[0].origin_place, legs[-1].destination_place)
    if not through:
        return False
    for leg in legs:
        rule = _rule(catalogue, leg.origin_place, leg.destination_place)
        if (
            not rule
            or leg.mode not in rule["modes"]
            or leg.mode not in through["modes"]
        ):
            return False
    return True


def parcel_allowed(parcel, *, legs=None):
    if not settings.COMMERCIAL_ROUTES_ENABLED:
        return True
    catalogue = _catalogue()
    rule = _rule(catalogue, parcel.pickup_place, parcel.delivery_place)
    declaration = parcel.commercial_declaration
    facts = (parcel.category, parcel.actual_weight_kg, parcel.declared_value_eur_cents)
    if (
        not rule
        or not isinstance(declaration, dict)
        or declaration.get("rule") != rule
        or declaration.get("documents") != sorted(rule["documents"])
        or not declaration.get("accepted_at")
        or not _within(rule, *facts)
    ):
        return False
    if legs is None:
        return True
    if not journey_allowed(legs, catalogue=catalogue):
        return False
    for leg in legs:
        segment = _rule(catalogue, leg.origin_place, leg.destination_place)
        if (
            leg.mode not in rule["modes"]
            or not _within(segment, *facts)
            or any(
                rule["documents"].get(name) != label
                for name, label in segment["documents"].items()
            )
        ):
            return False
    return True


def _directions():
    catalogue = _catalogue()
    if isinstance(catalogue, dict):
        for key in catalogue:
            if len(key) == 5 and key[2] == ">" and (rule := _parse(key, catalogue)):
                yield key[:2], key[3:], rule


def request_filter():
    if not settings.COMMERCIAL_ROUTES_ENABLED:
        return Q()
    allowed = Q(pk__in=[])
    for origin, destination, rule in _directions():
        allowed |= Q(
            pickup_place__country_id=origin,
            delivery_place__country_id=destination,
            commercial_declaration__rule=rule,
            commercial_declaration__documents=sorted(rule["documents"]),
            commercial_declaration__accepted_at__isnull=False,
            declared_value_eur_cents__gt=0,
            category__in=rule["categories"],
            actual_weight_kg__lte=Decimal(rule["max_weight_g"]) / 1000,
            declared_value_eur_cents__lte=rule["max_value_eur_cents"],
        )
    return allowed


def journey_filter():
    if not settings.COMMERCIAL_ROUTES_ENABLED:
        return Q()
    legs = JourneyLeg.objects.filter(journey_id=OuterRef("pk"))
    allowed = Q(pk__in=[])
    through = Q(pk__in=[])
    for origin, destination, rule in _directions():
        allowed |= Q(
            origin_place__country_id=origin,
            destination_place__country_id=destination,
            mode__in=rule["modes"],
        )
        through |= Q(
            start_place__country_id=origin, destination_place__country_id=destination
        ) & ~Exists(legs.exclude(mode__in=rule["modes"]))
    return through & ~Exists(legs.exclude(allowed))


def claim_limits(deal, at):
    """None preserves a non-commercial booking. Zero refuses a monetary claim."""
    if not settings.COMMERCIAL_ROUTES_ENABLED:
        return None
    parcel = deal.delivery_request
    declaration = parcel.commercial_declaration
    if not declaration:
        return None
    claims = declaration["rule"]["claims"]
    if not claims or not deal.pickup_confirmed_at:
        return 0
    elapsed = (at - deal.pickup_confirmed_at).total_seconds()
    if not 0 <= elapsed < claims["report_hours"] * 3600:
        return 0
    return min(parcel.declared_value_eur_cents, claims["max_eur_cents"])


def needs_claim_review(problem):
    if not settings.COMMERCIAL_ROUTES_ENABLED or not problem.claim_eur_cents:
        return False
    declaration = problem.deal.delivery_request.commercial_declaration
    claims = declaration.get("rule", {}).get("claims")
    return bool(claims and problem.claim_eur_cents >= claims["escalate_eur_cents"])
