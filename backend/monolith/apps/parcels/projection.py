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


def parcel_category_keys(delivery_request) -> list[str]:
    """Ordered unique product parent category keys, read from the row alone.

    Falls back to the summary category for rows written before product
    declarations.
    """

    if delivery_request is None:
        return []
    keys: list[str] = []
    products = getattr(delivery_request, "products", None)
    for product in products if isinstance(products, list) else ():
        if not isinstance(product, dict):
            continue
        key = product.get("category")
        if isinstance(key, str) and key and key not in keys:
            keys.append(key)
    if not keys:
        category = parcel_category(delivery_request)
        if category:
            keys.append(category)
    return keys


def traveler_product_lines(delivery_request) -> list[dict]:
    """The product lines anyone but the sender may see: no declared value, no proof."""

    products = getattr(delivery_request, "products", None)
    return [
        {
            "category": product.get("category"),
            "category_labels": product.get("category_labels"),
            "subcategory": product.get("subcategory"),
            "subcategory_labels": product.get("subcategory_labels"),
            "description": product.get("description") or "",
            "quantity": product.get("quantity"),
            "total_weight_kg": product.get("total_weight_kg"),
        }
        for product in (products if isinstance(products, list) else ())
        if isinstance(product, dict)
    ]


def parcel_weight_kg(delivery_request) -> str | None:
    weight = (
        delivery_request.actual_weight_kg if delivery_request is not None else None
    )
    return None if weight is None else str(weight)


def item_photo_media_id(parcel) -> int | None:
    """Primary item photo id (oldest first), or None when hidden or absent."""

    if parcel is None or parcel.hidden_at is not None:
        return None
    from .models import ParcelMedia

    photos = [
        media
        for media in parcel.media.all()
        if media.purpose == ParcelMedia.Purpose.ITEM_PHOTO
    ]
    return (
        min(photos, key=lambda media: (media.created_at, media.pk)).pk
        if photos
        else None
    )


def parcel_summary(delivery_request) -> dict:
    return {
        "title": parcel_title(delivery_request),
        "category": parcel_category(delivery_request),
        "weight_kg": parcel_weight_kg(delivery_request),
    }
