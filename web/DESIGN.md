---
name: Wassla public web
description: The app itself, playing one delivery over its own dotted Earth.
colors:
  ivory: "#F8F6F1"
  navy: "#042D49"
  ink: "#0E1F2C"
  text: "#4B5B68"
  blue: "#2A62A6"
  sun: "#FFCD28"
  green: "#0B5D4B"
typography:
  title:
    fontFamily: "Fraunces, Georgia, serif"
    fontWeight: 600
  body:
    fontFamily: "DM Sans, system-ui, sans-serif"
  arabicTitle:
    fontFamily: "El Messiri"
    fontWeight: 600
  arabicBody:
    fontFamily: "Noto Sans Arabic"
---

# Design: Wassla public web

This covers `web/`; the root DESIGN.md covers the app, whose look the home page follows.

## Home page

- **One idea:** the visitor sees what a parcel costs, and the app playing that very delivery. Few
  words; nothing to read before the price.
- **Ivory and navy**, one yellow action at a time, green for money received and done. Titles in the
  app's serif, El Messiri in Arabic. The supplied bilingual logo, never redrawn.
- **The Earth** is the app's: dotted land on navy, seen low over its edge, with a wide flat flight
  line. It turns only to choose a trip. Names stand on it, never on one another.
- **The film** has six named steps for the sender and six for the traveler. It plays by itself in
  view, stops on a tap, and rests on the last step. Nothing moves with reduced motion.
- **The phone** shows the app's real screens and words (`mobile/lib/l10n`), with the visitor's own
  trip, weight and price. The showcase parcel, two T-shirts, has a
  photo; the other example parcels wear the app's icons.
- **On a computer** the words, the trip and the phone share the first window. **On a phone** each has
  its own: the words over the Earth, the app, then the trip and its price. Cities are chosen in a sheet
  over the whole window, and the back button closes it.
- **Arabic** mirrors the page and the flight, never the geography or the row of countries.
- **Light:** once the Earth stands it is one picture. What moves is a layer the browser moves without
  drawing again; nothing runs while the page is out of view or paused.

## Legal, support and account pages

Ivory ground, navy titles in Fraunces (El Messiri in Arabic), DM Sans body, all in `assets/site.css`.
The top bar and footer are the home page's own, in the same place, so the site never seems to change;
"Home" stands above each title. Each document sits in white rounded cards beside a contents card that
stays in view on wide screens, with soft yellow notices and one yellow action, on Support.

## Always

- Show only what the app does. Say that people, parcels and prices are examples.
- No bitmap picture but the T-shirts' photo, no hosted asset, no inline style or script: the site's policy is
  `default-src 'self'`.
- Every tap target is a finger wide; every action works from the keyboard.
