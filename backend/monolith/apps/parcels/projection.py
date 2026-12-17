"""The parcel card fields, shared by every list projection that names a parcel.

A Deal list row, a chat thread row and a Match proposal name the same parcel.
They read it from this one place so the three payloads cannot drift on how a
blank title, an unset category or a decimal weight is written.
"""

from __future__ import annotations


def parcel_title(delivery_request) -> str:
    return (delivery_request.title if delivery_request is not None else "") or ""


def parcel_category(delivery_request) -> str:
    return (delivery_request.category if delivery_request is not None else "") or ""


def parcel_weight_kg(delivery_request) -> str | None:
    weight = (
        delivery_request.actual_weight_kg if delivery_request is not None else None
    )
    return None if weight is None else str(weight)


def parcel_summary(delivery_request) -> dict:
    return {
        "title": parcel_title(delivery_request),
        "category": parcel_category(delivery_request),
        "weight_kg": parcel_weight_kg(delivery_request),
    }
