# Wassla Google Play graphics

## Ready for owner review

| Asset | File | Format | Size |
| --- | --- | --- | ---: |
| App icon | [Shared icon](shared/app-icon/wassla.png) | 512 × 512, 32-bit sRGB PNG, opaque full square | 27,540 bytes |
| Feature graphic | [Shared feature graphic](shared/feature-graphic/wassla.png) | 1024 × 500, 24-bit sRGB PNG | 84,867 bytes |
| Contact sheet | [Owner review](review/contact-sheet.png) | 2024 × 1056, 24-bit sRGB PNG | 298,830 bytes |

The icon uses the original [ivory and yellow W](../wassla/02_app_icon/wassla-symbol-ivory.svg)
over the existing navy gradient extended to the corners. Google Play applies its own corner
mask and shadow. The feature artwork pairs the existing [bilingual wordmark](../wassla/01_logos/wassla-primary-ivory.svg)
with a parcel and the route-line motif from the [Flutter design system](../../DESIGN.md).
Both shared graphics can be used for English, French and Arabic.

The seven screenshot captions and matching alt text are editable in
[English](en/copy.json), [French](fr/copy.json) and [Arabic](ar/copy.json).
These are draft captions pending a comparison with the approved GP4 listing copy.
Latin captions use Fraunces. Arabic captions use Noto Sans Arabic with joined lettering,
right-aligned text and a mirrored route accent. The actual Arabic app screens still need
an Android RTL review.

## Android captures pending

The worktree started at `7a336191` on `main`. An ARM64 APK with the matching short commit
in its filename is available at `D:\Downloads\wassla-test-app\wassla-7a33619-release-arm64.apk`.
Confirm its provenance and configured API origin before using it. Capture needs a compatible
Android phone or emulator and a reachable, owner-approved test backend populated with synthetic
scenarios. This task found no configured emulator or connected Android device and did not
establish a capture environment with a test backend. The archived Flutter QA images served
as layout references. There are no store phone screenshots in this package yet.

1. Use an ARM64 test phone for the existing APK, or an emulator and an approved compatible
   build that targets the test backend. If a new build is needed, obtain Ismail’s approval first.
   Put AVD data, SDK and caches on `D:` where space permits. For a new local AVD, set
   `ANDROID_AVD_HOME` on `D:` before creating it.
2. Prepare a sender and a traveler in a test environment with an email-verified sender, an
   approved test traveler for trip and offer flows, and a separate traveler for the verification
   introduction. Prepare a matching trip, a parcel, a counter-offer, a chat and a delivery after
   pickup. Use synthetic accounts and supported test fixtures or sandbox flows. Keep identity
   documents, exact addresses, contact details, payment details and handoff codes outside the frame.
3. Use consistent light appearance and standard text size. Switch the app language from Profile
   and repeat each shot in English, French and Arabic. Capture portrait at 1080 × 1920 if possible.
   On a 1080 × 2400 test device, keep the full UI and check its displayed size after framing.
   Dismiss the keyboard and alerts. Use the Android screenshot tool with a clean status bar and
   no device artwork. Take screenshots of the running app with the planned states below.
   [Android screenshot guide](https://developer.android.com/studio/debug/am-screenshot)

| File stem | In-app screen and demo state |
| --- | --- |
| `01-discovery` | Home in Sending mode. Show upcoming trips for France to Algeria, such as Paris to Algiers. |
| `02-parcel` | Send a parcel. Show the Review step of a request for a small box of clothing with a city-level route. |
| `03-trip` | Add a journey in Traveling mode. Show a configured route with its stops and flight or road leg before publishing. |
| `04-negotiation` | Sender opens a traveler’s pending counter-offer. Show the response controls and only synthetic offer values. |
| `05-verification` | Profile → Identity check. Show the explanation and entry point before any document or selfie picker opens. |
| `06-messaging` | Chat thread with a short synthetic pickup conversation. Use generic display names and no real contact, location or code. |
| `07-progress` | Sender’s delivery after pickup. Show the route tracking card with a genuine test update and the next step. |

Store captures as `D:\wassla-play\raw\<en|fr|ar>\<file-stem>.png`. Confirm captions and alt
text against the final captures and GP4 before approval. Inspect every finished image for
readability at Play listing size, privacy, accurate status and correct Arabic RTL layout.
Record the source APK commit, device or AVD, test environment and capture date in the review.

## Export

The three editable SVGs and the offline exporter are in [source](source/). The icon and feature
SVGs include the existing mark paths and open directly in a vector editor. The screenshot header
SVG controls framing typography and styling. Edit the localized JSON for copy changes. For exact
rendering, use the exporter with the repository’s bundled fonts.

From the checkout or extracted review ZIP root, use Python 3.12 or later with Pillow and resvg-py
installed. The review exports were generated with Pillow 12.1.1 and resvg-py 0.5.0.

```powershell
py branding/google-play/source/export.py
py branding/google-play/source/export.py --captures D:\wassla-play\raw --output D:\wassla-play\export
```

The second command requires the complete 21-image set and writes shared graphics and localized
screenshots to `<output>/<locale>/phone-screenshots/` for the three locales. It scales
the complete capture proportionally inside an unbranded border. It checks the output size, PNG
mode and file size. Visual review is required for capture provenance, privacy, copy and RTL.

## Play requirements checked on 2026-12-05

- App icon: 512 × 512, 32-bit sRGB PNG, at most 1,024 KB, full square. Google Play applies masking
  and shadows. [Android Developers icon specifications](https://developer.android.com/distribute/google-play/resources/icon-design-specifications)
- Feature graphic: 1024 × 500, JPEG or opaque 24-bit PNG. The wordmark, parcel and route stops
  sit away from the outer edges. [Play Console graphic requirements](https://support.google.com/googleplay/android-developer/answer/9866151?hl=en#feature_graphic)
- Phones: 2–8 images, opaque 24-bit PNG or JPEG, up to 8 MB each, 320–3840 px per side, with the
  long side no more than 2.3 times the short side. The planned seven 1080 × 1920 images per locale
  meet the count and aspect ratio guidance and exceed the minimum of four for recommendation
  placements that use screenshots. The caption header uses 13% of the canvas, below Google’s 20%
  recommendation for taglines. [Play Console screenshot requirements](https://support.google.com/googleplay/android-developer/answer/9866151?hl=en#screenshots)
