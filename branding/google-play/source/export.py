"""Render Wassla's Play Store graphics and optionally frame Android captures."""

import argparse
from io import BytesIO
import json
from pathlib import Path
import xml.etree.ElementTree as ET

from PIL import Image, ImageDraw, ImageFont, ImageOps, PngImagePlugin
from resvg_py import svg_to_bytes

SOURCE = Path(__file__).resolve().parent
PACKAGE = SOURCE.parent
REPO = PACKAGE.parents[1]
FONTS = REPO / "mobile/assets/fonts"
SVG = "{http://www.w3.org/2000/svg}"
ET.register_namespace("", SVG[1:-1])

MIDNIGHT = "#021E33"
NAVY = "#042D49"
IVORY = "#F8F6F1"
YELLOW = "#FFCD28"
SRGB = PngImagePlugin.PngInfo()
SRGB.add(b"sRGB", bytes([0]))
PHONE_SIZE = (1080, 1920)
HEADER_HEIGHT = 248
MAX_PHONE_BYTES = 8_000_000
SCENES = (
    "01-discovery", "02-parcel", "03-trip", "04-negotiation",
    "05-verification", "06-messaging", "07-progress",
)



def render(svg, font=None):
    return Image.open(BytesIO(svg_to_bytes(
        svg_string=ET.tostring(svg, encoding="unicode"),
        skip_system_fonts=True,
        font_files=[str(font)] if font else [],
    ))).convert("RGBA")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def write_png(image, path, mode, size, limit=None):
    path.parent.mkdir(parents=True, exist_ok=True)
    image.convert(mode).save(path, optimize=True, pnginfo=SRGB)
    with Image.open(path) as exported:
        exported.verify()
    with Image.open(path) as exported:
        require((exported.format, exported.mode, exported.size) == ("PNG", mode, size),
                f"Unexpected PNG format or dimensions: {path}")
        require(exported.info.get("srgb") == 0, f"Missing sRGB tag: {path}")
        if mode == "RGBA":
            require(exported.getchannel("A").getextrema() == (255, 255),
                    f"The app icon must be full bleed: {path}")
    byte_count = path.stat().st_size
    require(limit is None or byte_count <= limit, f"PNG is too large: {path}")
    print(f"{path} | {size[0]} x {size[1]} | {mode} PNG | {byte_count:,} bytes")


def phone_header(locale, caption):
    svg = ET.parse(SOURCE / "phone-header.svg").getroot()
    text = svg.find(f"{SVG}text")
    text.text = caption
    font = FONTS / "Fraunces-Variable.ttf"
    if locale == "ar":
        text.attrib.update({
            "x": "1006", "direction": "rtl", "font-family": "Noto Sans Arabic",
            "font-size": "65", "text-anchor": "end",
        })
        svg.find(f"{SVG}g").set("transform", "translate(1080) scale(-1 1)")
        font = FONTS / "NotoSansArabic-Variable.ttf"
    # Check the rendered glyph bounds using the same font and layout as the export.
    background = svg.find(f"{SVG}rect")
    motif = svg.find(f"{SVG}g")
    svg.remove(background)
    svg.remove(motif)
    bounds = render(svg, font).getbbox()
    require(bounds and bounds[0] >= 48 and bounds[2] <= 1032 and
            bounds[1] >= 37 and bounds[3] <= 163,
            f"{locale} caption does not fit the header: {caption}")
    svg.insert(1, background)
    svg.insert(2, motif)
    return render(svg, font).convert("RGB")


def frame_phone(capture, header):
    size = capture.size
    require(capture.format == "PNG" and 1080 <= size[0] < size[1] <= 3840
            and 1920 <= size[1] <= size[0] * 2.3,
            f"Expected a portrait Android PNG at 1080 x 1920 or larger: {capture.filename}")
    phone = Image.new("RGB", PHONE_SIZE, NAVY)
    phone.paste(header, (0, 0))
    display = ImageOps.contain(capture.convert("RGB"), (968, 1620), Image.Resampling.LANCZOS)
    x = (PHONE_SIZE[0] - display.width) // 2
    y = HEADER_HEIGHT + 16
    ImageDraw.Draw(phone).rectangle((x - 2, y - 2, x + display.width + 1, y + display.height + 1),
                                    outline="#436379", width=2)
    phone.paste(display, (x, y))
    return phone


def review_sheet(icon, feature, headers):
    sheet = Image.new("RGB", (2024, 1056), IVORY)
    draw = ImageDraw.Draw(sheet)
    font = str(FONTS / "DMSans-Variable.ttf")
    title = ImageFont.truetype(font, 50)
    heading = ImageFont.truetype(font, 27)
    label = ImageFont.truetype(font, 21)

    draw.text((38, 27), "Wassla  /  Google Play graphics", MIDNIGHT, font=title)
    draw.text((38, 109), "App icon  ·  512 × 512", MIDNIGHT, font=heading)
    draw.text((418, 109), "Feature graphic  ·  1024 × 500", MIDNIGHT, font=heading)
    sheet.paste(icon.resize((332, 332), Image.Resampling.LANCZOS).convert("RGB"), (38, 152))
    sheet.paste(feature.resize((680, 332), Image.Resampling.LANCZOS).convert("RGB"), (418, 152))

    draw.rounded_rectangle((1156, 152, 1986, 484), radius=16, fill=MIDNIGHT)
    draw.text((1190, 198), "PHONE SCREENSHOTS", YELLOW, font=heading)
    draw.text((1190, 252), "7 screens per language", IVORY, font=title)
    draw.text((1190, 333), "English, French and Arabic captions below", IVORY, font=heading)
    draw.text((1190, 394), "Android captures pending  ·  Captions await GP4 review",
              IVORY, font=heading)

    draw.text((38, 537), "Caption proofs", MIDNIGHT, font=heading)
    for col, scene in enumerate(SCENES):
        x = 38 + col * 280
        draw.text((x, 610), scene[3:].capitalize(), MIDNIGHT, font=label)
        for row, locale in enumerate(headers):
            y = 645 + row * 125
            thumb = headers[locale][scene].resize((264, 61), Image.Resampling.LANCZOS)
            sheet.paste(thumb, (x, y))
            draw.text((x, y + 67), locale.upper(), MIDNIGHT, font=label)
    return sheet


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=PACKAGE)
    parser.add_argument("--captures", type=Path, help="Folder containing en, fr and ar Android PNGs")
    args = parser.parse_args()
    require(not args.captures or not args.output.resolve().is_relative_to(REPO),
            "Choose a staging output outside the repository when framing raw captures.")

    headers = {}
    for locale in ("en", "fr", "ar"):
        copy = json.loads((PACKAGE / locale / "copy.json").read_text(encoding="utf-8"))
        shots = copy["phone_screenshots"]
        require(tuple(shots) == SCENES, f"Unexpected screenshot slots for {locale}")
        alt_texts = [copy["app_icon_alt"], copy["feature_graphic_alt"]]
        alt_texts.extend(shot["alt"] for shot in shots.values())
        require(all(0 < len(alt) <= 140 for alt in alt_texts), f"Invalid alt text for {locale}")
        headers[locale] = {scene: phone_header(locale, shot["caption"])
                           for scene, shot in shots.items()}

    if args.captures:
        # Validate and frame the complete set before writing any store screenshots.
        framed = {}
        for locale, scenes in headers.items():
            for scene, header in scenes.items():
                with Image.open(args.captures / locale / f"{scene}.png") as capture:
                    framed[locale, scene] = frame_phone(capture, header)

    icon = render(ET.parse(SOURCE / "app-icon.svg").getroot())
    feature = render(ET.parse(SOURCE / "feature-graphic.svg").getroot())
    write_png(icon, args.output / "shared/app-icon/wassla.png", "RGBA", (512, 512), 1_024_000)
    write_png(feature, args.output / "shared/feature-graphic/wassla.png", "RGB", (1024, 500))
    if args.captures:
        for (locale, scene), phone in framed.items():
            path = args.output / locale / "phone-screenshots" / f"{scene}.png"
            write_png(phone, path, "RGB", PHONE_SIZE, MAX_PHONE_BYTES)
    else:
        write_png(review_sheet(icon, feature, headers), args.output / "review/contact-sheet.png",
                  "RGB", (2024, 1056))


if __name__ == "__main__":
    main()
