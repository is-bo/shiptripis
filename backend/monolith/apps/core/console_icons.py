"""The staff console's drawings: line icons, and the flags of the launch countries.

Inline SVG on purpose: the console loads no icon font and no image for them. Every
icon is drawn on a 24 by 24 grid with the current text colour; `templatetags/console`
gives it its size.
"""

ICONS = {
    "add": '<path d="M12 5v14M5 12h14"/>',
    "again": '<path d="M20 12a8 8 0 0 1-14 5.3M4 12a8 8 0 0 1 14-5.3"/><path d="M18.5 3v4h-4M5.5 21v-4h4"/>',
    "alert": '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5v5.2M12 16h.01"/>',
    "approve-box": (
        '<path d="M12 3.2 20 7.6v3.2M4 7.6v8.8l7 3.9M4 7.6 12 12l8-4.4zM12 12v4.5"/>'
        '<path d="m14.2 18 2.3 2.3L21 15.8"/>'
    ),
    "arrow": '<path d="M4 12h15.5M13.5 6l6 6-6 6"/>',
    "back": '<path d="M14.5 5.5 8 12l6.5 6.5"/>',
    "bank": '<path d="M3.5 9.5 12 4.5l8.5 5zM5.5 9.5v7M10 9.5v7M14 9.5v7M18.5 9.5v7M3.5 19.5h17"/>',
    "book": '<path d="M5 18.5V6a2 2 0 0 1 2-2h12v14.5"/><path d="M19 20.5H7a2 2 0 0 1 0-4h12M9 8.2h6"/>',
    "box": (
        '<path d="M12 3.2 20 7.6v8.8l-8 4.4-8-4.4V7.6z"/>'
        '<path d="M4 7.6 12 12l8-4.4M12 12v8.8M8 5.4l8 4.4"/>'
    ),
    "button": (
        '<path d="M9.5 14.5H7a4 4 0 0 1 0-8h10a4 4 0 0 1 3.4 6.1"/>'
        '<path d="m12.2 11.2 7.3 3-3.2 1.1-1.2 3.2z"/>'
    ),
    "camera": (
        '<path d="M4 8h3.5L9 5.5h6L16.5 8H20a1 1 0 0 1 1 1v9.5a1 1 0 0 1-1 1H4a1 1 0 0 '
        '1-1-1V9a1 1 0 0 1 1-1z"/>'
        '<circle cx="12" cy="13.3" r="3.5"/>'
    ),
    "car": (
        '<path d="M4 16.5v-4.2l1.9-4.7A2 2 0 0 1 7.7 6.3h8.6a2 2 0 0 1 1.8 1.3l1.9 4.7v4.2a1 1 '
        '0 0 1-1 1H5a1 1 0 0 1-1-1z"/>'
        '<path d="M4.2 12.2h15.6M6 17.5v1.7M18 17.5v1.7M7.5 14.9h.01M16.5 14.9h.01"/>'
    ),
    "card": '<rect x="3.5" y="5.5" width="17" height="13" rx="2"/><path d="M3.5 10h17M7 14.7h3.5"/>',
    "chart": (
        '<rect x="3.5" y="5" width="17" height="14" rx="2"/>'
        '<path d="M7.5 15v-2.5M12 15V9M16.5 15v-4.2"/>'
    ),
    "chat": '<path d="M4 5.5h16v11H11l-4.5 4v-4H4z"/><path d="M8 9.5h8M8 12.7h5"/>',
    "check": '<path d="m5 12.5 4.7 4.7L19.5 7"/>',
    "clock": '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.2V12l3.2 2"/>',
    "close": '<path d="M6 6l12 12M18 6 6 18"/>',
    "copy": (
        '<rect x="8.5" y="8.5" width="11.5" height="11.5" rx="2"/>'
        '<path d="M15.5 8.5V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v7.5a2 2 0 0 0 2 2h2.5"/>'
    ),
    "done": '<circle cx="12" cy="12" r="8.5"/><path d="m8.2 12.3 2.7 2.7 5-5.4"/>',
    "down": '<path d="m5.5 9.5 6.5 6.5 6.5-6.5"/>',
    "download": '<path d="M12 4v11M7.5 11l4.5 4.5 4.5-4.5M4.5 15.5V19a1 1 0 0 0 1 1h13a1 1 0 0 0 1-1v-3.5"/>',
    "eye": (
        '<path d="M2.8 12C5 7.8 8.2 5.7 12 5.7s7 2.1 9.2 6.3c-2.2 4.2-5.4 6.3-9.2 6.3S5 16.2 '
        '2.8 12z"/>'
        '<circle cx="12" cy="12" r="2.8"/>'
    ),
    "eye-off": (
        '<path d="M5.5 7.7A14 14 0 0 0 2.8 12c2.2 4.2 5.4 6.3 9.2 6.3 1.5 0 2.9-.3 4.2-1M9.8 '
        '6c.7-.2 1.4-.3 2.2-.3 3.8 0 7 2.1 9.2 6.3-.6 1.2-1.3 2.2-2.1 3M4 4l16 16"/>'
    ),
    "failed": '<circle cx="12" cy="12" r="8.5"/><path d="m9 9 6 6M15 9l-6 6"/>',
    "file": '<path d="M6 3.5h8l4.5 4.5v12.5H6z"/><path d="M14 3.5V8h4.5M9 12.5h6M9 16h6"/>',
    "flask": (
        '<path d="M9.5 4h5M10.5 4v5.5L5 18.5A1.2 1.2 0 0 0 6 20.3h12a1.2 1.2 0 0 0 '
        '1-1.8l-5.5-9V4M8 14.5h8"/>'
    ),
    "food": (
        '<path d="M7.5 11v9.5M5 3.5v4.5a2.5 2.5 0 0 0 5 0V3.5M7.5 3.5v5M17 13.5v7M17 3.5c-2.2 '
        '1.2-3.2 3.7-3.2 7v3H17z"/>'
    ),
    "go": '<path d="m9.5 5.5 6.5 6.5-6.5 6.5"/>',
    "grid": (
        '<rect x="4" y="4" width="6.5" height="6.5" rx="1.2"/>'
        '<rect x="13.5" y="4" width="6.5" height="6.5" rx="1.2"/>'
        '<rect x="4" y="13.5" width="6.5" height="6.5" rx="1.2"/>'
        '<rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.2"/>'
    ),
    "headphones": (
        '<path d="M4.5 14v-2a7.5 7.5 0 0 1 15 0v2"/>'
        '<rect x="3.5" y="13.5" width="4" height="6" rx="1.5"/>'
        '<rect x="16.5" y="13.5" width="4" height="6" rx="1.5"/>'
    ),
    "history": '<path d="M4 12a8 8 0 1 0 2.6-5.9L4 8.5"/><path d="M4 4.5v4h4M12 8v4.3l3 1.7"/>',
    "home": '<path d="M4 10.5 12 4l8 6.5V19a1 1 0 0 1-1 1h-4.5v-5.5h-5V20H5a1 1 0 0 1-1-1z"/>',
    "id": (
        '<rect x="3.5" y="5.5" width="17" height="13" rx="2"/>'
        '<circle cx="8.8" cy="11" r="1.9"/>'
        '<path d="M5.9 15.9c.4-1.5 1.5-2.2 2.9-2.2s2.5.7 2.9 2.2M14.5 10h3.2M14.5 13.5h3.2"/>'
    ),
    "info": '<circle cx="12" cy="12" r="8.5"/><path d="M12 11.2v4.8M12 8h.01"/>',
    "key": '<circle cx="8" cy="15.5" r="4"/><path d="m11 12.6 8.5-8.5M16 7.5l2.7 2.7M13.5 10l2 2"/>',
    "lock": (
        '<rect x="5" y="10.5" width="14" height="9.5" rx="2"/>'
        '<path d="M8 10.5V8a4 4 0 0 1 8 0v2.5M12 14.5v1.8"/>'
    ),
    "mail": '<rect x="3.5" y="5.5" width="17" height="13" rx="2"/><path d="m4 7 8 6 8-6"/>',
    "menu": '<path d="M4 7h16M4 12h16M4 17h16"/>',
    "moon": '<path d="M19.5 14.5A8 8 0 0 1 9.5 4.5a8 8 0 1 0 10 10z"/>',
    "note": '<path d="M5 4.5h14v10l-5 5H5z"/><path d="M19 14.5h-5v5M8.5 9h7M8.5 12.5h3.5"/>',
    "off": '<circle cx="12" cy="12" r="8.5"/><path d="m6.2 6.2 11.6 11.6"/>',
    "out": '<path d="M14 5h5v5M19 5l-8.5 8.5M11 5H6a1 1 0 0 0-1 1v12a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-5"/>',
    "pause": '<circle cx="12" cy="12" r="8.5"/><path d="M10 9v6M14 9v6"/>',
    "people": (
        '<circle cx="9" cy="8.5" r="3.2"/>'
        '<path d="M3 19.5c.5-3.4 2.8-5.2 6-5.2s5.5 1.8 6 5.2M15.7 5.7a3 3 0 0 1 0 5.7M18 '
        '14.8c1.7.8 2.7 2.4 3 4.7"/>'
    ),
    "perfume": (
        '<rect x="6.5" y="10" width="11" height="10.5" rx="2"/>'
        '<path d="M9.5 10V7.5h5V10M11 7.5v-3h2v3M10 15h4"/>'
    ),
    "person": '<circle cx="12" cy="8" r="3.6"/><path d="M5 20c.6-3.9 3.2-6 7-6s6.4 2.1 7 6"/>',
    "phone": '<rect x="7" y="3.5" width="10" height="17" rx="2"/><path d="M11 17.5h2"/>',
    "photo": (
        '<rect x="3.5" y="5" width="17" height="14" rx="2"/>'
        '<circle cx="8.5" cy="10" r="1.6"/>'
        '<path d="m4 17 5-4.5 3.5 3 3-2.5 4.7 4"/>'
    ),
    "photo-off": (
        '<path d="M7.5 5H19.5a1 1 0 0 1 1 1v11.5M17 19H5.5a2 2 0 0 1-2-2V6M4 4l16 16"/>'
        '<path d="m4 17 5-4.5 3.5 3"/>'
    ),
    "pill": (
        '<rect x="2.9" y="8.5" width="18.2" height="7" rx="3.5" transform="rotate(-45 12 12)"/>'
        '<path d="m9.5 9.5 5 5"/>'
    ),
    "place": (
        '<path d="M12 21c4.5-4.3 6.8-7.8 6.8-10.8a6.8 6.8 0 0 0-13.6 0C5.2 13.2 7.5 16.7 12 '
        '21z"/>'
        '<circle cx="12" cy="10.2" r="2.4"/>'
    ),
    "plane": (
        '<path d="M10.5 21v-1.5l1.5-1v-4.7L4 16v-2l8-5V4.5a1.5 1.5 0 0 1 3 0V9l8 '
        '5v2l-8-2.2v4.7l1.5 1V21L13.5 20z" transform="translate(-1.5 0)"/>'
    ),
    "pulse": '<path d="M3 12.5h4l2.5-7 5 13 2.5-6h4"/>',
    "records": (
        '<ellipse cx="12" cy="6.5" rx="7.5" ry="2.8"/>'
        '<path d="M4.5 6.5v11c0 1.5 3.4 2.8 7.5 2.8s7.5-1.3 7.5-2.8v-11M4.5 12c0 1.5 3.4 2.8 '
        '7.5 2.8s7.5-1.3 7.5-2.8"/>'
    ),
    "refund": '<path d="M8.5 5 4.5 9l4 4"/><path d="M4.5 9H15a4.8 4.8 0 0 1 0 9.6H8.5"/>',
    "report": '<path d="M5.5 21V4M5.5 5c4.5-2 7 2 12.5 0v8.5c-5.5 2-8-2-12.5 0"/>',
    "scales": (
        '<path d="M12 4v16M7.5 20h9M5 7.5h14"/>'
        '<path d="m5 7.5-2.5 6a2.7 2.7 0 0 0 5 0zM19 7.5l-2.5 6a2.7 2.7 0 0 0 5 0z"/>'
    ),
    "search": '<circle cx="10.8" cy="10.8" r="6.3"/><path d="m15.5 15.5 5 5"/>',
    "ship": (
        '<path d="M4 13.5h16l-2 5.2c-1.3 0-1.8-.7-3-.7s-1.8.7-3 .7-1.8-.7-3-.7-1.7.7-3 .7z"/>'
        '<path d="M6.5 13.5V9h11v4.5M9.5 9V5.5h5V9"/>'
    ),
    "shirt": '<path d="M9 4.5 4 7l1.5 4.5L8 10.8v8.7h8v-8.7l2.5.7L20 7l-5-2.5a3 3 0 0 1-6 0z"/>',
    "shoe": (
        '<path d="M3.5 17.5v-7l3 1.5 3-3.5c1.5 3 4 4.5 7.5 5 2.5.4 3.5 1.5 3.5 4zM3.5 '
        '17.5v1.7h17v-1.7"/>'
    ),
    "signout": '<path d="M10 4.5H6a1 1 0 0 0-1 1v13a1 1 0 0 0 1 1h4M10 12h10M16 8l4 4-4 4"/>',
    "sliders": (
        '<path d="M4 7h9M17.5 7H20M4 17h2.5M11 17h9M4 12h3.5"/>'
        '<circle cx="15.2" cy="7" r="2.2"/>'
        '<circle cx="8.7" cy="17" r="2.2"/>'
        '<path d="M12 12h8"/>'
        '<circle cx="9.8" cy="12" r="2.2"/>'
    ),
    "staff": (
        '<circle cx="10" cy="8" r="3.4"/>'
        '<path d="M3.5 19.5c.5-3.7 2.9-5.6 6.5-5.6 1 0 1.9.1 2.7.4"/>'
        '<path d="M17.5 13.5c1.2.8 2.4 1 3.5 1 0 3.3-1 5.3-3.5 6.5-2.5-1.2-3.5-3.2-3.5-6.5 1.1 '
        '0 2.3-.2 3.5-1z"/>'
    ),
    "star": '<path d="m12 4 2.5 5.2 5.7.7-4.2 3.9 1.1 5.7L12 16.7l-5.1 2.8L8 13.8 3.8 9.9l5.7-.7z"/>',
    "ticket": (
        '<path d="M4 9.5V7a1 1 0 0 1 1-1h14a1 1 0 0 1 1 1v2.5a2.5 2.5 0 0 0 0 5V17a1 1 0 0 1-1 '
        '1H5a1 1 0 0 1-1-1v-2.5a2.5 2.5 0 0 0 0-5z"/>'
        '<path d="M14.5 6v2.2M14.5 11v2M14.5 15.8V18"/>'
    ),
    "trip": (
        '<path d="M3 20.5h18"/>'
        '<path d="m4.2 11.4 2 4.2c.3.6 1 .9 1.7.7l11-3.7c1-.3 1.5-1.3 '
        '1.2-2.2-.3-1-1.4-1.5-2.4-1.2l-3.4 1.1-5.3-4.8-2 .7 2.9 5.7-3 1-1.5-1.8z"/>'
    ),
    "upload": '<path d="M12 15.5v-11M7.5 8.5 12 4l4.5 4.5M4.5 15.5V19a1 1 0 0 0 1 1h13a1 1 0 0 0 1-1v-3.5"/>',
    "wallet": (
        '<path d="M4 8.5V6.8a1 1 0 0 1 1-1h12.5M4 8.5h15a1 1 0 0 1 1 1V18a1 1 0 0 1-1 1H5a1 1 '
        '0 0 1-1-1z"/>'
        '<path d="M20 12h-3.5a1.8 1.8 0 0 0 0 3.6H20"/>'
    ),
    "warn": '<path d="M12 4.2 21 19.5H3z"/><path d="M12 10v4.2M12 16.9h.01"/>',
}


#: ISO country code: (English name, drawing on an 18 by 12 field). The nineteen launch
#: countries; a place anywhere else simply shows no flag.
FLAGS = {
    "AE": (
        "United Arab Emirates",
        ('<path fill="#fff" d="M0 0h18v12H0z"/><path fill="#00732F" d="M0 0h18v4H0z"/>'
        '<path fill="#1B1B1B" d="M0 8h18v4H0z"/><path fill="#CE2B37" d="M0 0h5v12H0z"/>'),
    ),
    "BE": (
        "Belgium",
        ('<path fill="#FAD201" d="M0 0h18v12H0z"/><path fill="#1B1B1B" d="M0 0h6v12H0z"/>'
        '<path fill="#CE2B37" d="M12 0h6v12h-6z"/>'),
    ),
    "CA": (
        "Canada",
        ('<path fill="#fff" d="M0 0h18v12H0z"/>'
        '<path fill="#D52B1E" d="M0 0h4.5v12H0zM13.5 0H18v12h-4.5zM9 2.3l.8 1.5.9-.4-.3 1.9 '
        '1.3-.9.2.8 1.1.2-1 1.2.4.7-2.2.3.1 1.7h-.6l.1-1.7-2.2-.3.4-.7-1-1.2 1.1-.2.2-.8 '
        '1.3.9-.3-1.9.9.4z"/>'),
    ),
    "CH": (
        "Switzerland",
        ('<path fill="#D52B1E" d="M0 0h18v12H0z"/>'
        '<path fill="#fff" d="M7.9 2.5h2.2v2.4h2.4v2.2h-2.4v2.4H7.9V7.1H5.5V4.9h2.4z"/>'),
    ),
    "CN": (
        "China",
        ('<path fill="#DE2910" d="M0 0h18v12H0z"/>'
        '<path fill="#FFDE00" d="m3.6 1.6.6 1.7H6L4.6 4.4l.5 1.7-1.5-1-1.5 1 .5-1.7L1.2 '
        '3.3H3zM7.2 1.2h.9v.9h-.9zM8.5 2.7h.9v.9h-.9zM8.5 4.5h.9v.9h-.9zM7.2 5.9h.9v.9h-.9z"/>'),
    ),
    "DE": (
        "Germany",
        ('<path fill="#1B1B1B" d="M0 0h18v4H0z"/><path fill="#D00" d="M0 4h18v4H0z"/>'
        '<path fill="#FFCE00" d="M0 8h18v4H0z"/>'),
    ),
    "DZ": (
        "Algeria",
        ('<path fill="#fff" d="M0 0h18v12H0z"/><path fill="#0B6B3A" d="M0 0h9v12H0z"/>'
        '<path fill="#CE2B37" d="M11.3 8.7a3.4 3.4 0 1 1 0-5.4 2.8 2.8 0 1 0 0 5.4zM12.9 6l-3.2 '
        '1.05 2-2.75v3.4l-2-2.75z"/>'),
    ),
    "ES": (
        "Spain",
        '<path fill="#C8102E" d="M0 0h18v12H0z"/><path fill="#F6C500" d="M0 3h18v6H0z"/>',
    ),
    "FR": (
        "France",
        ('<path fill="#fff" d="M0 0h18v12H0z"/><path fill="#1E3A8A" d="M0 0h6v12H0z"/>'
        '<path fill="#CE2B37" d="M12 0h6v12h-6z"/>'),
    ),
    "GB": (
        "United Kingdom",
        ('<path fill="#1F2F6B" d="M0 0h18v12H0z"/>'
        '<path stroke="#fff" stroke-width="2.4" d="m0 0 18 12M18 0 0 12"/>'
        '<path stroke="#C8102E" stroke-width="1" d="m0 0 18 12M18 0 0 12"/>'
        '<path fill="#fff" d="M7 0h4v12H7z"/><path fill="#fff" d="M0 4h18v4H0z"/>'
        '<path fill="#C8102E" d="M7.9 0h2.2v12H7.9z"/><path fill="#C8102E" d="M0 4.9h18v2.2H0z"/>'),
    ),
    "IT": (
        "Italy",
        ('<path fill="#fff" d="M0 0h18v12H0z"/><path fill="#008C45" d="M0 0h6v12H0z"/>'
        '<path fill="#CD212A" d="M12 0h6v12h-6z"/>'),
    ),
    "MA": (
        "Morocco",
        ('<path fill="#C1272D" d="M0 0h18v12H0z"/>'
        '<path fill="none" stroke="#006233" stroke-width=".9" d="m9 2.8 1.9 5.9-5-3.65h6.2l-5 '
        '3.65z"/>'),
    ),
    "NL": (
        "Netherlands",
        ('<path fill="#fff" d="M0 0h18v12H0z"/><path fill="#AE1C28" d="M0 0h18v4H0z"/>'
        '<path fill="#21468B" d="M0 8h18v4H0z"/>'),
    ),
    "PT": (
        "Portugal",
        ('<path fill="#DA291C" d="M0 0h18v12H0z"/><path fill="#046A38" d="M0 0h7.2v12H0z"/>'
        '<circle cx="7.2" cy="6" r="2.3" fill="#FFE900"/><circle cx="7.2" cy="6" r="1.2" fill="#DA291C"/>'),
    ),
    "QA": (
        "Qatar",
        ('<path fill="#8A1538" d="M0 0h18v12H0z"/>'
        '<path fill="#fff" d="M0 0h5l2 1-2 1 2 1-2 1 2 1-2 1 2 1-2 1 2 1-2 1 2 1-2 1H0z"/>'),
    ),
    "SA": (
        "Saudi Arabia",
        ('<path fill="#006C35" d="M0 0h18v12H0z"/><path stroke="#fff" stroke-width="1.1" d="M4.5 4.6h9"/>'
        '<path stroke="#fff" stroke-width=".8" d="M5.5 8h7M11.5 7.2v1.6"/>'),
    ),
    "TN": (
        "Tunisia",
        ('<path fill="#E70013" d="M0 0h18v12H0z"/><circle cx="9" cy="6" r="3.4" fill="#fff"/>'
        '<path fill="#E70013" d="M10.3 8a2.4 2.4 0 1 1 0-4 1.95 1.95 0 1 0 0 4zM11 6l-2 .65 '
        '1.25-1.7v2.1L9 5.35z"/>'),
    ),
    "TR": (
        "Türkiye",
        ('<path fill="#E30A17" d="M0 0h18v12H0z"/>'
        '<path fill="#fff" d="M9.2 8.4a3.1 3.1 0 1 1 0-4.8 2.5 2.5 0 1 0 0 4.8zM12.4 6l-2.5.8 '
        '1.55-2.13v2.66L9.9 5.2z"/>'),
    ),
    "US": (
        "United States",
        ('<path fill="#fff" d="M0 0h18v12H0z"/>'
        '<path stroke="#B22234" stroke-width=".95" d="M0 .5h18M0 2.34h18M0 4.18h18M0 6h18M0 '
        '7.85h18M0 9.7h18M0 11.5h18"/><path fill="#3C3B6E" d="M0 0h7.6v6.4H0z"/>'),
    ),
}
