# Localized place refresh

Switching the app language, or a device language change the app follows, refreshes the place names on the active screens in place. Public listings, place-bearing reads and the place picker results update to the new language without resetting the screen or the typed query.

The refresh uses the existing R3F `Accept-Language` header on API requests.

Server-reviewed names and the fallback to official names stay as [the R3F rule](../PLACE_NAMES_ARABIC_REVIEW.md) sets them. No synthetic translations.

Matching is unchanged. Stored drafts and user-entered text are not localized.
