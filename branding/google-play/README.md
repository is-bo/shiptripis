# Wassla Google Play graphics

| Asset | File | Format |
| --- | --- | --- |
| App icon | [Shared icon](shared/app-icon/wassla.png) | 512 × 512, 32-bit sRGB PNG, opaque full square |
| Feature graphic | [Shared feature graphic](shared/feature-graphic/wassla.png) | 1024 × 500, 24-bit sRGB PNG |
| Phone screenshots | [English](en/phone-screenshots) · [French](fr/phone-screenshots) · [Arabic](ar/phone-screenshots) | Eight per language, 1080 × 1920, 24-bit sRGB PNG |
| Contact sheet | [Owner review](review/contact-sheet.png) | 2300 × 2052, 24-bit sRGB PNG |

The icon uses the original [ivory and yellow W](../wassla/02_app_icon/wassla-symbol-ivory.svg).
The feature graphic pairs the [bilingual wordmark](../wassla/01_logos/wassla-primary-ivory.svg) with
a parcel and the route-line motif from the [Flutter design system](../../DESIGN.md).
Use both shared graphics for all three languages.

The captions and alt text are in [English](en/copy.json), [French](fr/copy.json) and
[Arabic](ar/copy.json). The captions are drafts pending a comparison with approved GP4 copy.
Latin captions use Fraunces. Arabic captions use Noto Sans Arabic with right-aligned text
and a mirrored route accent. The real app render fills the glass of an unbranded handset.
The campaign uses navy, yellow and ivory backgrounds with a route line behind the handset.

## Screenshot provenance

On 2026-12-05, the installed Flutter SDK rendered the application widgets from Wassla
`7a336191` in a temporary widget-test harness on Windows. It used the app’s theme, bundled
fonts and localizations, with synthetic responses from the repository’s test adapter. The logical
viewports were rasterized at 3× with English, French and Arabic UI. The app
ran in the Flutter test runner. A device or emulator pass is still available if needed before
submission. GP4 wording and final listing approval remain with Ismail.

| File stem | Screen and synthetic state |
| --- | --- |
| `01-discovery` | Trips leaving soon shows Paris to Algiers, Lyon to Oran and Marseille to Constantine with synthetic traveler portraits and different departure dates. |
| `01a-trip-preview` | A tap on Karim’s listing opens the trip sheet. The real itinerary shows a drive from Paris to Lyon, a transfer and a flight to Algiers, with local departure and arrival times. |
| `02-parcel` | Send a parcel shows a synthetic photo of winter clothes in a box, added through the app’s picker. |
| `03-trip` | Add a journey shows the first road leg and its timing controls. |
| `04-negotiation` | Offer history shows Karim’s portrait, counter-offer and response controls. |
| `05-verification` | Identity check explains verification and shows empty document-upload controls. |
| `06-messaging` | A delivery chat shows Karim’s portrait and a short synthetic pickup conversation. |
| `07-progress` | A parcel after pickup shows a confirmed boarding step and scheduled arrival. |

The discovery portrait PNGs and generation prompts are in [demo-avatars](source/demo-avatars/README.md).
The portraits were generated for these examples and served locally through the app’s avatar component.
The [parcel photo](source/demo-item-photo.jpg) was generated for this package with built-in imagegen
and selected in the real form using the test gallery and synthetic upload response.

All 24 renders passed the local widget harness. The export checks cover dimensions, PNG mode,
an sRGB tag and file size. The review sheet covers the rendered captions, privacy and app
directionality across all three languages.

[Generation prompt for the synthetic parcel photo](source/demo-item-photo.md).

## Edit and export

The [editable SVGs and exporter](source/) use the repository’s bundled fonts. The icon and
feature SVGs open directly in a vector editor. Edit `phone-graphic.svg` for the handset and the route artwork, `phone_layout.py` for the locale
and scene placements, and the localized JSON files for caption line breaks. The review ZIP includes the unframed Flutter PNGs in `raw/`,
organized by locale, so that captions and framing can be regenerated without fetching application
data.

From the checkout or extracted review ZIP root, use Python 3.12 or later with Pillow and
resvg-py installed. This package used Pillow 12.1.1 and resvg-py 0.5.0.

```powershell
py branding/google-play/source/export.py
py branding/google-play/source/export.py --captures .\raw --output D:\wassla-play\export
```

The first command regenerates the shared icon and feature graphic. The second writes the complete
graphics package and contact sheet from the 24 source PNGs. To use new Android captures, keep the
same file stems under each locale and supply the capture directory in place of `.\raw`. Keep the
full Flutter viewport visible and use only synthetic test data.

## Google Play requirements checked on 2026-12-05

- App icon. 512 × 512, 32-bit sRGB PNG, at most 1,024 KB, full square. Google Play applies masking
  and shadows. [Android Developers icon specifications](https://developer.android.com/distribute/google-play/resources/icon-design-specifications)
- Feature graphic. 1024 × 500, JPEG or opaque 24-bit PNG. [Play Console graphic requirements](https://support.google.com/googleplay/android-developer/answer/9866151?hl=en#feature_graphic)
- Phone screenshots. 2–8 images per locale, opaque 24-bit PNG or JPEG, up to 8 MB each, 320–3840 px
  per side, with the long side at most 2.3 times the short side. The eight 1080 × 1920 images per
  locale meet the count, size and 9:16 aspect guidance. The two-line captions stay in the upper fifth of the canvas. Google recommends avoiding
  device imagery. The requested handset treatment uses an unbranded frame and the ZIP retains
  unframed source PNGs. [Play Console screenshot requirements](https://support.google.com/googleplay/android-developer/answer/9866151?hl=en#screenshots)
