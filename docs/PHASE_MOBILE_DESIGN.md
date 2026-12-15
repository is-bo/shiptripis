# Shared mobile design system

The phone app keeps Wassla’s bundled Fraunces for page and section headings and DM Sans for the interface, including tabular digits for amounts and codes. Noto Sans Arabic is the primary family for Arabic and the fallback for Arabic runs in English and French. All three ship under the SIL Open Font License.

| Use | Material role | Size | Weight |
|---|---|---|---|
| Page heading | headlineSmall | 24 | 700 |
| Section | titleLarge | 20 | 600 |
| Card | titleMedium | 16 | 600 |
| Long text | bodyLarge | 16 | 400 |
| Secondary | bodyMedium | 14 | 400 |
| Caption | bodySmall | 12 | 400 |
| Button | labelLarge | 16 | 600 |
| Bottom navigation | labelMedium | 12 | 500 |

Use the roles from `mobile/lib/design/typography.dart` with `AppSpace`, `AppRadius`, `AppIconSize` and the semantic colours in `tokens.dart`. The page gutter and card padding are 16 dp. The spacing scale is 4, 8, 12, 16, 24 and 32 dp. Controls have a 48 dp minimum target. Filled and outlined buttons start at 56 dp. The header and navigation reserve space for scaled text. Narrow segmented controls stack their options.

The owner requested a separate visual review of 18 views across French, English and Arabic. The comparisons use Flutter widget renders with synthetic data. The review covers normal and enlarged text. It does not exercise hardware keyboards, platform font rasterization or physical devices.

The theme tests check the bundled font stack, text roles and AA contrast on semantic surface and status pairs. The narrow form test also checks Android tap targets. Pricing widget tests now bring the action fully into view and assert it can be hit before tapping. All pricing expectations remain in place.
