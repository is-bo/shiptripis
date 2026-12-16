# Parcel details, photos and private evidence

A member now needs the same permission to read a parcel and to obtain a signed photo link. Senders, travelers in an existing negotiation and travelers on a deal keep access to their history. Other members need a request addressed to them or a request eligible for listing. A staff hide or a block in either direction prevents that access. Rejected requests use the same detail message. The photo endpoint checks access before looking up the media id.

The existing serializer keeps the tracking number on the sender's request only. A traveler still needs funding for exact locations. The Flutter request page already renders its translated forbidden state for HTTP 403.

Staged photo cleanup checks age and attachment again under the same row lock that posting uses. It skips locked rows, keeps rows after a storage error and retries on the next run. Member dispute evidence links now carry `Cache-Control: no-store` and `Referrer-Policy: no-referrer`.

The audience tests compare both routes for each parcel status, including private requests, history, moderation and stale open rows. The cleanup tests use two PostgreSQL connections to reproduce a claim during cleanup, plus a failing storage client and retry. The dispute tests check both denied and authorized reads.
