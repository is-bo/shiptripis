"""Create an editable SVG composition around a real Flutter screen."""

from base64 import b64encode
from io import BytesIO
import xml.etree.ElementTree as ET

from PIL import Image, ImageOps

SVG = "{http://www.w3.org/2000/svg}"
XLINK = "{http://www.w3.org/1999/xlink}"
ET.register_namespace("xlink", XLINK[1:-1])

# Background start and end, reflected light, primary ink, secondary ink and route.
NIGHT = ("#031929", "#0C405A", "#237791", "#F8F6F1", "#FFCD28", "#FFCD28")
GOLD = ("#FFE47C", "#EBA931", "#FFF1BD", "#042D49", "#233D43", "#7B5100")
IVORY = ("#FCF9EF", "#DCCBAF", "#FFF8D5", "#042D49", "#78501E", "#A36122")
DEEP = ("#032534", "#082640", "#1E677A", "#F8F6F1", "#FFCD28", "#FFCD28")

# Layout shifts the phone and route slightly from panel to panel.
PANELS = (
    (NIGHT, 15, 0, False),
    (IVORY, -10, -220, True),
    (GOLD, -21, -155, True),
    (DEEP, 12, -326, False),
    (IVORY, -18, 50, True),
    (NIGHT, 18, -110, False),
    (GOLD, -18, -285, True),
    (DEEP, 14, 111, False),
)


def by_id(svg, name):
    return svg.find(f".//*[@id='{name}']")


def box(svg, name, x, y, width, height):
    by_id(svg, name).attrib.update(
        dict(x=str(x), y=str(y), width=str(width), height=str(height))
    )


def compose(source, brand, capture, locale, caption, scene_index):
    svg = ET.parse(source).getroot()
    (start, end, light, ink, accent, track), offset, shift, reflect = PANELS[scene_index]
    rtl = locale == "ar"
    light_surface = ink == "#042D49"
    for name, color in (("field-start", start), ("field-end", end), ("pool-color", light)):
        by_id(svg, name).set("stop-color", color)
    for name in ("sweep", "contours", "travel-line", "stops"):
        by_id(svg, name).set("stroke", track)
    by_id(svg, "stops").set("fill", end)
    route_transform = f"translate({1080 if reflect != rtl else 0} {shift})"
    if reflect != rtl:
        route_transform += " scale(-1 1)"
    by_id(svg, "route").set("transform", route_transform)

    mark = by_id(svg, "mark")
    mark.set("x", "76" if rtl else "900")
    symbol = brand / ("wassla-symbol-navy.svg" if light_surface else "wassla-symbol-ivory.svg")
    mark.extend(ET.parse(symbol).getroot().findall(f"{SVG}path"))

    lines = caption.splitlines()
    if len(lines) != 2 or not all(lines):
        raise ValueError(f"{locale} needs two caption lines: {caption!r}")
    font = "NotoSansArabic" if rtl else "Fraunces"
    for name, line, color in zip(("line-one", "line-two"), lines, (ink, accent)):
        text = by_id(svg, name)
        text.text = line
        text.set("fill", color)
        if rtl:
            # resvg lays out the Arabic run RTL while anchoring the text box at its right edge.
            text.attrib.update({
                "x": "1004", "direction": "rtl", "text-anchor": "end",
                "font-family": "Noto Sans Arabic", "font-size": "99",
            })

    if (capture.format != "PNG" or not
            1080 <= capture.width < capture.height <= 3840 or not
            1920 <= capture.height <= capture.width * 2.3):
        raise ValueError(f"Expected a portrait PNG at 1080 × 1920 or larger: {capture.filename}")
    screen = ImageOps.contain(capture.convert("RGB"), (851, 1446), Image.Resampling.LANCZOS)
    width, height = screen.size
    x = (1080 - width) // 2 + (-offset if rtl else offset)
    y = 401 + (1446 - height) // 2
    for name in ("glass-area", "capture", "glass-edge"):
        box(svg, name, x, y, width, height)

    box(svg, "ambient", x - 22, y - 7, width + 74, height + 84)
    box(svg, "contact", x - 24, y - 12, width + 55, height + 52)
    box(svg, "shell", x - 27, y - 30, width + 54, height + 60)
    box(svg, "rim", x - 24, y - 27, width + 48, height + 54)
    box(svg, "bezel", x - 13, y - 16, width + 26, height + 32)
    box(svg, "upper-button", x - 32, y + 259, 11, 99)
    box(svg, "lower-button", x - 32, y + 378, 11, 103)
    box(svg, "power-button", x + width + 21, y + 339, 11, 146)

    data = BytesIO()
    screen.save(data, format="PNG")
    by_id(svg, "capture").set(f"{XLINK}href", "data:image/png;base64," +
                              b64encode(data.getvalue()).decode("ascii"))
    return svg, font
