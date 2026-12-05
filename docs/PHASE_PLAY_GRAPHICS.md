# Google Play graphic assets

Prepared on 2026-12-05 from `main` at `7a336191`. Scope is release marketing artwork and
the screenshot handoff. See the [package](../branding/google-play/README.md) for files,
capture states, locale copy and the export command.

| Done when | Evidence |
| --- | --- |
| Existing brand renders as a compliant store icon | 512 × 512 RGBA PNG with an sRGB chunk, full opacity and the original W geometry. |
| Navy and yellow feature artwork meets size and format requirements | 1024 × 500 RGB PNG with the existing bilingual wordmark, an illustrated parcel and a route. |
| Seven planned shots have English, French and Arabic captions | Twenty-one rendered captions on the [review sheet](../branding/google-play/review/contact-sheet.png), with matching editable copy and alt text. GP4 approval remains pending. |
| Phone images show actual Android screens | Pending a compatible device and approved synthetic test environment. The capture plan maps all seven shots to existing Flutter screens. |
| Owner can inspect and edit the graphics | Standalone SVG artwork and a reusable phone-header layout are in the package. |

Local checks cover deterministic export, PNG decoding, dimensions, channel mode, size, tagged
sRGB, icon opacity, caption bounds, Arabic shaping and RTL alignment. The phone compositor was
checked with an in-memory test pattern. Production app, backend and test files are outside this change.
The PR remains subject to the normal CI and gate review, including Schema drift.
