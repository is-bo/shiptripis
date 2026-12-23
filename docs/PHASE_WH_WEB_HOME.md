# Phase WH: the new home page of the public site

Asked by Ismail on 2026-12-23, who tried the page and approved it. The home page in English, French and Arabic
is new; the legal, support, prohibited items and account deletion pages look and work as before. No server
code, no migration, no deployment.

## What a visitor sees

- The price of a parcel at once, following its trip (70 cities in the 19 countries) and weight, by the server's
  formula. The page says that it is an example and that the app gives the exact price.
- The app on a phone, playing one delivery in six steps, as a sender or as a traveler, with the visitor's own
  trip.
- The app's dotted Earth, which turns to choose a country and a city.
- "Coming soon to iPhone and Android" in words, a short "Good to know", and links to every other page.

## How it is built

- **Static files, as before.** `tools/web/home/build.py` writes the four pages, `home.css` and `home.js` from
  `tools/web/home/src/`; CI fails when they differ. No library and no package.
- **Prices.** `home.js` repeats the server's formula with its seeded settings. `test_prices.py` compares some
  20,000 prices with the server's own code in CI. A price changed later in Business settings does not reach the
  page.
- **The back button on a phone.** The sheet where cities are chosen covers the page, so it has one entry in the
  browser's history while it is open. Back closes it. Closed by its button, by Escape or by turning to the wide
  layout, that entry is taken away. On a computer nothing covers the page and no entry is added.
- **Pictures.** The Earth in the app's screens is an SVG. The T-shirts of the opening trip have a photo of 2 KB,
  asked for by Ismail: they are the showcase parcel. The other example parcels wear the app's icons.
- **Fonts** come from the one script, `tools/web/build_fonts.py`. The home page shares Fraunces and DM Sans with
  the other pages; Arabic has El Messiri (8 KiB) and a small Noto (18 KiB) of its own.

## Removed

The WebGL globe with its scripts, pictures, generator and tests, the old home pages with their styles in
`site.css` (611 lines left of 1,263) and JetBrains Mono.

## Tests that changed

`globe.test.mjs` tested the globe that is gone. `page.test.mjs` and `layers.test.mjs` take its place in CI: they
run the built pages in a small stand-in for the browser, in three languages, on phone and computer sizes.
`check_static_web.py` asks the home pages for their own stylesheet and every other page for `site.css`.

## Before it goes live

- The 19 countries must be open in the live app: the page names them all.
- The stores' links and official badge files, once the app is there. The page says iPhone too, and no iPhone app
  is released yet.
- A look on a real phone and in real browsers, the back button and back gesture included.
- French and Arabic read by a native speaker.
- The legal pages are still drafts.
