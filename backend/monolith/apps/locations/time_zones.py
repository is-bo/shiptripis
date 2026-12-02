"""The clock each catalogue place keeps.

The server answers "what time is it there?" so no client has to. Journey times
are shown and entered in the clock of each place, and the zone follows from the
catalogue's own country and coordinates, never from a device's setting.
"""

from __future__ import annotations

# The names are canonical tz-database zones because the mobile app bundles the
# IANA default database, which drops backward links such as Indian/Reunion,
# Indian/Mayotte and America/Guadeloupe (same rules as the zones used).
#
#: (country, zone, lat_min, lat_max, lon_min, lon_max), inclusive.
#: The overseas territories a country default would put on the wrong clock.
_OVERSEAS_BOXES = (
    ("ES", "Atlantic/Canary", 27.0, 29.5, -18.5, -13.0),
    ("FR", "America/Puerto_Rico", 15.8, 16.6, -61.9, -60.9),  # Guadeloupe
    ("FR", "America/Martinique", 14.3, 14.95, -61.3, -60.7),
    ("FR", "America/Cayenne", 2.0, 6.0, -54.7, -51.5),
    ("FR", "Asia/Dubai", -21.5, -20.8, 55.1, 55.9),  # Réunion
    ("FR", "Africa/Nairobi", -13.1, -12.6, 44.9, 45.4),  # Mayotte
)

_COUNTRY_ZONES = {
    "DZ": "Africa/Algiers",
    "FR": "Europe/Paris",
    "ES": "Europe/Madrid",
    "DE": "Europe/Berlin",
}


def time_zone_for(country_code: str, latitude, longitude) -> str | None:
    """The IANA zone of one catalogue place, or None outside the launch countries.

    A place without coordinates takes its country's default; an overseas box
    wins over that default, first match first.
    """

    if latitude is not None and longitude is not None:
        lat, lon = float(latitude), float(longitude)
        for country, zone, lat_min, lat_max, lon_min, lon_max in _OVERSEAS_BOXES:
            if (
                country == country_code
                and lat_min <= lat <= lat_max
                and lon_min <= lon <= lon_max
            ):
                return zone
    return _COUNTRY_ZONES.get(country_code)
