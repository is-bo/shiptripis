# Google Play graphic assets

Prepared on 2026-12-05 from `main` at `7a336191`. Scope is release marketing artwork and
screenshot preparation. See the [package](../branding/google-play/README.md) for source artwork,
render provenance, scene descriptions and export commands.

| Done when | Evidence |
| --- | --- |
| Existing brand renders as a compliant store icon | 512 × 512 RGBA PNG with an sRGB chunk, full opacity and the original W geometry. |
| Navy and yellow feature artwork meets size and format requirements | 1024 × 500 RGB PNG with the existing bilingual wordmark, an illustrated parcel and a route. |
| Eight shots have English, French and Arabic captions | Twenty-four 1080 × 1920 PNGs with enlarged app views, unbranded handset frames and localized display captions on the [contact sheet](../branding/google-play/review/contact-sheet.png), with matching editable copy and alt text. |
| Phone images show actual app screens | The owner approved capturing the real Flutter widgets using the project’s widget-test method with synthetic data. The Flutter test runner opened the trip sheet by tapping a listing and selected the demo parcel photo through the app’s picker flow. |
| Owner can inspect and edit the graphics | Standalone SVG artwork, editable caption files and an editable handset composition are in the package. |

The local capture harness passed all 24 cases. Visual review covered the renders and Arabic RTL.
Export checks covered format, dimensions, color mode, sRGB tags, file size and repeatability.
The capture harness was temporary and source changes are limited to assets, local export tooling
and release records. Ismail requested that CI be stopped while this draft is under review. A merge
continues to require the repository gate, including Schema drift. Final GP4 wording and listing
submission are pending owner approval.
