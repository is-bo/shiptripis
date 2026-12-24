# Wassla public website

Static files, served as they are. The home page in English (`/`, `/en/`), French (`/fr/`) and
Arabic (`/ar/`, right to left), and the Terms, Privacy, prohibited items, Support and account
deletion pages. The product and legal pages are drafts pending final French, EU and Algerian
review.

## Run locally

From the repository root:

```bash
python -m http.server 4173 --directory web
```

Open <http://localhost:4173/>. The server has no build step or runtime
dependency; a CDN or any static host can serve the directory as-is. Canonical
and OpenGraph links are root-relative so they follow the deployed origin. The
absolute origin in `sitemap.xml` and `robots.txt` must be set by the deployment
template before launch; the checked-in example intentionally does not claim a
real domain.

## Home page

`index.html`, `en/`, `fr/`, `ar/` and `assets/home/home.css` and `home.js` are written by
`tools/web/home/build.py` from `tools/web/home/src/`. Change the source, never these files:

```bash
python tools/web/home/build.py            # writes the pages; needs node
python tools/web/home/build.py --check    # fails when the pages differ from the source
python tools/web/home/test_prices.py      # home.js and the server price a parcel alike
node --test tools/web/home/*.test.mjs     # what a visitor does; no package, no browser
```

`src/strings.py` holds every word in the three languages, `src/page.html` and `src/parts/` the page
and the app's screens, `src/home.js` the price, the film and the Earth. The outline of the land is
read from the app's own `mobile/lib/design/earth_land.dart`. The script is one file without a
library; without it the page stands as text and pictures. `home.js` repeats the server's price
formula with the seeded settings, so a price changed in Business settings does not reach the page.

When the app is in the stores, their links and official badges take the place of "Coming soon".
Design decisions are in [DESIGN.md](DESIGN.md).

## Fonts

The faces the mobile app bundles are subset and served from this origin: the production CSP is
`default-src 'self'`, so a hosted font would not load.

```bash
python tools/web/build_fonts.py
```

It reads the variable fonts out of `mobile/assets/fonts/`, pins the axes the site does not use and
subsets each face to its range. In `web/assets/fonts/`: Fraunces 66 KiB, DM Sans 36 KiB and Noto Sans
Arabic 154 KiB, shared with the hosted payment pages. In `web/assets/home/fonts/`, for the home page
alone, cut to its weights and letters: Fraunces 25 KiB, DM Sans 17 KiB, El Messiri 8 KiB and Noto Sans
Arabic with its figures 18 KiB. `home/build.py` stops when a word uses a letter they do not have; add it
to `HOME_LATIN` or `HOME_ARABIC`. Requires `fonttools` and `brotli`.

Fonts are kept 30 days by the browser: give a changed one a new name. `home.css` and `home.js` are kept a
year under an address that names their content (`?v=`), which `home/build.py` writes.

`tools/check_static_web.py` fails the build if the stylesheet asks for a face
that is not there, references anything external, uses `@import` or a `data:`
URI, or if a page forgets its stylesheet or either favicon. `tools/web/home/dom.mjs` refuses an inline
`style` in anything the home page's script writes, for the same policy.

## Screenshots

`tools/web/shot.sh <url> <out.png> [width] [height]` renders a page with
headless Edge. Note the floor documented in that script: Edge on Windows will
not lay out below ~492 CSS px, so phone widths have to be reviewed in a browser
that emulates the viewport properly.

## Email boundary

The website only links to support mailboxes. Transactional email remains on
the existing durable Django `OutboundMessage` outbox and Go email worker, sent
through Sender.net's REST API from contact@wassla.eu (`infra/vps/EMAIL.md`).
Its API token lives only in the deployment's secret file; no credentials belong
in this tree. The
outbox resolves a delivery code only while rendering the final recipient
message from its sealed `secret_ref`; it never stores it in Redis, an event
payload, logs or a notification row.

Production deliverability still requires a verified sending domain with SPF,
DKIM and DMARC, a monitored contact@wassla.eu mailbox, and a monitored
Sender.net account.
