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
    ("PT", "Atlantic/Azores", 36.5, 40.0, -31.5, -24.5),
    ("PT", "Atlantic/Madeira", 32.3, 33.3, -17.5, -16.0),
)

_COUNTRY_ZONES = {
    "DZ": "Africa/Algiers",
    "FR": "Europe/Paris",
    "ES": "Europe/Madrid",
    "DE": "Europe/Berlin",
    "GB": "Europe/London",
    "PT": "Europe/Lisbon",
    "TR": "Europe/Istanbul",
    # China keeps one official clock; GeoNames' Asia/Urumqi is the unofficial
    # Xinjiang time, so it is not used.
    "CN": "Asia/Shanghai",
    "AE": "Asia/Dubai",
    "QA": "Asia/Qatar",
    "SA": "Asia/Riyadh",
    "MA": "Africa/Casablanca",
    "TN": "Africa/Tunis",
    "BE": "Europe/Brussels",
    "NL": "Europe/Amsterdam",
    "IT": "Europe/Rome",
    "CH": "Europe/Zurich",
}

#: Countries spanning several clocks that no small table of boxes can draw.
#: Each catalogue place there carries its own source zone (``metadata
#: ["time_zone"]``, reviewed when the catalogue is built), and only the zones
#: tzdata's zone1970.tab lists for that country are accepted, so a stray or
#: unknown value answers None rather than a wrong clock.
_SOURCE_ZONES = {
    "US": frozenset(
        {
            "America/Adak",
            "America/Anchorage",
            "America/Boise",
            "America/Chicago",
            "America/Denver",
            "America/Detroit",
            "America/Indiana/Indianapolis",
            "America/Indiana/Knox",
            "America/Indiana/Marengo",
            "America/Indiana/Petersburg",
            "America/Indiana/Tell_City",
            "America/Indiana/Vevay",
            "America/Indiana/Vincennes",
            "America/Indiana/Winamac",
            "America/Juneau",
            "America/Kentucky/Louisville",
            "America/Kentucky/Monticello",
            "America/Los_Angeles",
            "America/Menominee",
            "America/Metlakatla",
            "America/New_York",
            "America/Nome",
            "America/North_Dakota/Beulah",
            "America/North_Dakota/Center",
            "America/North_Dakota/New_Salem",
            "America/Phoenix",
            "America/Sitka",
            "America/Yakutat",
            "Pacific/Honolulu",
        }
    ),
    "CA": frozenset(
        {
            "America/Cambridge_Bay",
            "America/Dawson",
            "America/Dawson_Creek",
            "America/Edmonton",
            "America/Fort_Nelson",
            "America/Glace_Bay",
            "America/Goose_Bay",
            "America/Halifax",
            "America/Inuvik",
            "America/Iqaluit",
            "America/Moncton",
            "America/Panama",
            "America/Phoenix",
            "America/Puerto_Rico",
            "America/Rankin_Inlet",
            "America/Regina",
            "America/Resolute",
            "America/St_Johns",
            "America/Swift_Current",
            "America/Toronto",
            "America/Vancouver",
            "America/Whitehorse",
            "America/Winnipeg",
        }
    ),
}


def time_zone_for(
    country_code: str, latitude, longitude, source_zone: str | None = None
) -> str | None:
    """The IANA zone of one catalogue place, or None outside the catalogue.

    A place without coordinates takes its country's default; an overseas box
    wins over that default, first match first. In a country listed in
    ``_SOURCE_ZONES`` the place's own reviewed source zone is the answer, and
    nothing else is.
    """

    if country_code in _SOURCE_ZONES:
        allowed = _SOURCE_ZONES[country_code]
        return source_zone if source_zone in allowed else None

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


#: The country a device's own zone is in, for the launch countries' zones.
#: A zone two countries share answers the one named last. The extra names are
#: links some phones and browsers still answer with.
_ZONE_COUNTRY = {
    **{zone: "CA" for zone in _SOURCE_ZONES["CA"] - {"America/Panama"}},
    **{zone: "US" for zone in _SOURCE_ZONES["US"]},
    **{zone: country for country, zone in _COUNTRY_ZONES.items()},
    "America/Puerto_Rico": "US",
    "America/Indianapolis": "US",
    "America/Louisville": "US",
    "America/Montreal": "CA",
    "America/Thunder_Bay": "CA",
    "America/Yellowknife": "CA",
    "Asia/Istanbul": "TR",
    "Asia/Urumqi": "CN",
}


def country_of_zone(zone: str) -> str | None:
    """The launch country whose clock this is, or None."""

    return _ZONE_COUNTRY.get(zone)
