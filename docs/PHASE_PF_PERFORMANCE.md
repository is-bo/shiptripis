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

**Server settings**

- Postgres plans the app's queries without JIT and with `join_collapse_limit=4`.
- Python collects cyclic garbage less often after the application has loaded.
- A repeated city or airport search answers from the worker's memory for 10 minutes. It is the public catalogue only,
  keyed by language and address, never in Redis.
- The public proxy compresses the API's answers and the pages; fonts and the globe stay 30 days on the device.
