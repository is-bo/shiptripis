# B2 · Personal data retention

The existing hourly worker runs the sweeps. Business settings has four
independently versioned periods in whole days. Each defaults to 90 days and accepts 90 to 36,500 days inclusive.
Changing a period requires the settings permission, current revision,
confirmation and a reason. A shorter period can make rows due on the next
pass. Invalid or incomplete settings cannot authorize a purge.

| Class | Start the clock after | What changes |
| --- | --- | --- |
| Delivery media | Last linked closure and end of protection | Remove attached parcel objects and rows. Delete incident and dispute files and mark the original records. Preserve claim outcomes. |
| Chat | Last closure, moderation decision and message creation | Erase the body, inbox preview and report text. Retain the message identifier and removal time for retries. |
| Payment evidence | Last use, review or replacement and linked case closure | Delete the encrypted object, record a receipt and deny later reads. Preserve current and pending documents, ledger entries, payout references and bank accounting records. |
| Contacts | Last closure, contact change, guest link expiry or consumption and mail handling | Clear recipient records, guest receipt emails, provider replay email, link labels and seeds, guest Terms email and corresponding sent mail details. Retain Terms version and acceptance facts. |
| ID and ticket images | Existing fixed 90 days after decision | Keep the existing account erasure path and open dispute protection. Pending reviews stay available. |

## Protection and retries

The server checks terminal delivery state, active incidents, disputes, arrival
and chat reports, captured deposits, unsettled payments, refund decisions,
payouts and scoped finance holds. A preservation order in
`core_retention_hold` keeps the named member's data and related cases until
release. Its reference identifies the order without copying case details.
An order is a restricted administrative record. This package adds no public
or helper command to create or lift one. Do not treat a preference change as
retirement of a usable payout destination.

The sweeps recheck eligibility under locks and rotate a bounded set of
candidate IDs. A failed delete stays eligible for another attempt. A missing
object counts as removed. Expired case files cannot get a new viewing link
while deletion retries. An issued link may remain usable until it expires.
Keep signed URLs, image bytes, keys and personal fields out of purge logs.
Current exports read the retained fields. Previously downloaded files,
transport logs and external inboxes are outside the database sweep.

New ID and payout images go through bounded pixel decoding, orientation and
re-encoding. New dispute uploads accept text and still images. Existing
private video evidence follows the same case and deletion gates.

## External verification before release

No provider, server or backup configuration was changed or inspected live.
Confirm the effective object version and lifecycle rules for each bucket,
including encrypted payment documents, old versions, incomplete uploads and
replicas. Confirm expiry of retained logs, exported reports and every backup
copy independently. A successful object delete can be a delete marker.
Rehearse recovery in isolation with synthetic cases, reapply holds and the
latest erasure records before allowing reads, run the due sweeps, and verify
both a held case and a removed case from storage and the database. Record
the evidence and actual provider dates before promising full removal.
