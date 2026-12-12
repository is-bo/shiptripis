# Parcel drafts and safe posting retries

An unfinished posting belongs to one account and one sign-in. The app writes it to encrypted device storage before opening the camera or gallery, before uploading the selected file, before submitting the posting and on leaving the form. It remembers catalogue places, the form answers, the step, the photo path and the upload identifiers. It stores no coordinates, private location records or image bytes. A fresh trip selection still opens a new form.

The app refuses to open the picker if it cannot save first. A vanished file leaves the photo requirement visible. A pending file can be retried with its original upload key. A staged photo keeps its server ID. The existing picker guard still discards unowned camera results.

The store serializes reads, writes and deletes through the existing device queue. Start over, a successful post and sign-out clear the saved draft. Closing the previous sign-in invalidates its writes before the screen is disposed. Another sign-in cannot restore a leftover record. The app discards corrupt drafts and drafts at least 24 hours old when read.

## Posting a request

Each draft has a random UUID. The server accepts it as an optional operation key, unique to the sender. A repeat of the same validated input returns the existing request, its accepted pricing and current deposit summary. Different validated input under that key returns a conflict with the authenticated sender’s original parcel ID. The sender can open that parcel and review it. Edited answers stay intact and the app never assigns a new key or sends a second post automatically. No new photo, payment order, event or route alert is produced on replay.

Migration 0017 adds the key, a digest of the validated inputs, an optional copy of the accepted pricing and a conditional unique index. Unkeyed requests keep their existing behavior. The sender lock precedes the staged-photo lock. A refused deposit still rolls back the parcel and photo attachment together.

## Verification

Tests cover simultaneous submissions, changed terms, sender isolation, rollback, a lost response, fresh-container restore, expiration, damaged storage, late writes, sign-out, Start over, a failed checkpoint and missing or staged files. The migration was applied to a fresh local PostgreSQL database and its schema compared with the contract.
