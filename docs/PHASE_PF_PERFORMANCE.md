# Phase PF: faster and lighter

Asked by Ismail on 2026-12-23: the phone app, the web pages and the server as fast and light as possible, with no
bug, no break and no change of price, match, status, right or look. It must run smoothly on the current server
(4 cores, 8 GB) with 5,000 users.

## What changed

**Lists**

- The trip list walks the departures ahead in time order (new index `journey_leg_departure_idx`) and stops when the
  page is full, instead of sorting every trip. Its rows are loaded after the page is chosen.
- Find Travelers, "Requests for your trip" and the discovery lists rank ids first, then load only the rows they show.
- The places of a list are read once each (`attach_places`), not once per row.
- Home's "some fit you" hints and the counts on the browse screens (`GET /api/discovery/matches`) are counts now:
  the server stops at the fourth fit instead of ranking 200 candidates, and sends `fits` instead of rows no screen
  shows. App and server change together, in the same release.
- A trip that has finished or stopped is left out by its stored status first; `with_lifecycle` still decides the rest.
- An airport that serves two cities no longer lists a parcel twice in "Requests for your trip".
- Trips, matches and proposals read their places in the same query, and a match builds its proposal fields once.
- The first page of a list is read before it is counted; a list that fits one page is not counted at all.
- Notifications read only the rules of the channels a member has.
- **SQL written once per process.** More than half of the server's work per request was Django writing the same SQL
  again. `prepared_read` (`apps/core/prepared.py`) keeps the SQL of a read and binds each call's values. The hints,
  the browse lists, the member's trips, parcels, deals, offers and chats, the ratings on a card and the business
  settings use it. It keeps no answer: every call reads the database. It refuses a clock, a switch or a calculation
  hidden inside a read, and the test suite compares the SQL of every call with a freshly built one (`conftest.py`).
- The hints look first at the trips (or parcels) between the same two cities and dates. They head the order the full
  search gives, so three of them answer the question without that search.

**Server settings**

- Postgres plans the app's queries without JIT and with `join_collapse_limit=4`.
- Python collects cyclic garbage less often after the application has loaded.
- The public proxy may use 1.5 GB and one core (`compose.yml`; it was 512 MB and half a core), and each live
  connection holds 8 KB of copy buffers there instead of 64 KB. With 1,000 people at once it went over 512 MB and was
  stopped, which cuts everyone off; that was the first thing to break. This replaces the `caddy` line of
  `PHASE_VPS_SIZING.md`: the caps now add up to 7.5 GB, 8.25 GB while the nightly backup
  runs, 8.5 GB during a maintenance command. They are ceilings, not
  reservations; the measured use is in the table below.
- An unused connection of a phone is closed after 75 seconds instead of 5 minutes.
- A repeated city or airport search answers from the worker's memory for 10 minutes. It is the public catalogue only,
  keyed by language and address, never in Redis.
- The public proxy compresses the app's answers and the public pages; fonts stay 30 days on the device. Sign-in, the
  staff console and guest payment carry secrets and are not compressed, as before.

**The phone app**

- The released app goes from 29.4 to 26.5 MB (arm64 APK): the names used to read a crash stay in the build artifact,
  and nineteen flags replace a package that carried every country's.
- A connection stays open for a minute between screens (it was three seconds).
- A live connection still ends with its five-minute token. The server now says so a minute ahead (`auth.expiring`)
  and the app opens the next one first, so no event is missed and the lists are not all read again. The bound of the
  hardening is unchanged.
- **Parcel photos.** A square of 48 to 96 points used to download the stored photo, 450 to 970 KB, at every visit.
  The upload now also stores a 288 px copy, 14 to 26 KB (`ParcelMedia.small_object_key`), and the same authorised
  route signs it with `?size=small`. It is deleted with the photo. If it cannot be made the upload still succeeds and
  lists show the photo, as they do for photos stored before this change. The phone keeps both sizes under the
  photo's id, never the signed address, and wipes them at sign-out, as it already does for chat photos.

**The new home page of the public site**

- 205 KB on a first visit becomes 135 KB in French and English, 166 KB becomes 138 KB in Arabic: fonts cut to the
  weights and letters the page sets, script and styles without their comments. On a slow phone (1.6 Mb/s, processor
  slowed four times) the first text shows after 1.1 s instead of 1.4 to 1.5 s.
- The script and the styles carry their content in their address and stay a year on the device; a changed file has
  another address.
- Same look: full-page pictures in the three languages at 360, 844 and 1280 px differ only by the rounding of
  letter edges.

**The staff console**

- A list whose rows join other tables picks the page's rows first and joins for those only (`_page` in
  `console_views.py`). On a copy with 50,000 members the deliveries waiting for a confirmation go from 0.44 to
  0.12 s, open trips from 0.30 to 0.11 s, payouts from 0.26 to 0.07 s, tickets to check from 0.21 to 0.06 s.
- Ten lists of the owner's technical pages name the records they show, so they stop reading them row by row or
  joining fifteen tables: 205 reads become 5, 0.55 s becomes 0.05 s.
- A separate, larger rewrite of the console gave 20 to 40 ms more per page for 1,500 more lines, with a second copy of
  the rules that name a delivery's stage. It was not kept.

## Stress test

On a private copy: 5,000 members and their trips, parcels, deals and chats, the production images' settings and the
limits of `compose.yml` (application 3 cores and 3 GB, Postgres 2 cores and 2 GB, proxy). No real member, payment,
email or push. The machine has 4 cores like the server but also runs the simulated phones, so the server itself has
somewhat more room than these numbers. Processor speed, disk and the distance to the phones differ, so a figure
here is a comparison between two versions of the code, not a promise in seconds.

A simulated phone opens the app (12 reads, two live connections), then reads a screen every few seconds. In the first
test 1,000 people arrive, 20 opening the app each second; a figure is the time until the whole opening screen has its
answers, middle phone and slowest 5%.

| Test | Before | After |
| --- | --- | --- |
| Opening the app with 160 people there | 1.8 s, 2.5 s | 0.6 s, 0.9 s |
| With 480 people there | 4.1 s, 5.0 s | 0.8 s, 1.2 s |
| With 960 people there | 9.3 s, 10 s | 2.6 s, 3.9 s |
| Server work for one opening of the app (application process only) | 180 to 250 ms | 60 ms |
| 1,000 people with live connections | proxy stopped at 512 MB, everyone cut off | no failure, proxy 0.8 GB |
| 5,000 phones connected, 10,000 live connections, nobody tapping | not reached | held: proxy 1.15 GB, application 2.3 GB |
| 2,000 people tapping without a pause | not reached | no failure, middle answer 11 s |

What it means for the current server: 5,000 members, of whom 5 to 10 % use the app in the same minutes, fit with
room to spare. 5,000 phones may stay connected at once. Around 1,000 people tapping in the same minute is where
answers start to slow down, and nothing breaks beyond it: people wait. The next step then is processor cores.

## Checks

- Every changed answer was compared with the old code, body by body, on the same data: 818 answers, none different
  (Find Travelers' `fits`, which is new, apart). 2,220 console pages, for the five staff roles: none different.
- Read-count limits that went up, each by the reads named beside it in the test: Find Travelers 10 to 12 (the two
  cities' airports are read ahead, ids are ranked before rows are loaded), the request-to-trips scan 5 to 7, the
  trip-to-requests scan 7 to 8, two browse lists by one. The reads are small and replace one large one; the counts still do not grow
  with the number of rows. Limits that went down: Home's hints and two place searches. Every changed test is listed
  in the pull request.
- Migrations: `trips` 0019 (one index), `parcels` 0025 (`small_object_key`, empty for existing photos).

## To know at the release

- The app and the server are released together: Home's hints changed shape.
- Many phones of one mobile operator can share one address. The firewall allows 500 connections per address; a
  phone holds up to 14 for the minute after it opens the app, then a few. Before, it let them go after 3 seconds.
- A limit on the app's connections was tried and taken out: Dio counts the wait for a free one as a failure to
  connect, so behind six slow reads a payment would have been refused after 12 seconds. Whole screens were slower too.
