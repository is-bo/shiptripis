# Phase AG: account deletion, small version

Asked by Ismail on 2026-12-23. The staged deletion of `PHASE_B1_STAGED_DELETION.md` stays undecided until the
legal answer, before public launch.

## What changed

1. **Staff delete an account.** The public page promises deletion by email, and nobody could do it. A Super Admin
   (`manage_users`) now has "Delete account" on the person page. The blockers and the erasure are the ones of the
   app, in one function (`accounts.deletion.delete_for_member`). Staff type the address the request came from; it
   must be the account's own, and it is checked, never stored. When something is still open, the request is kept
   under People, Asked to leave, and nothing is deleted.
   - Refused: a staff account, a banned account (deleting it would lift the ban), a person the staff member had a
     delivery with, an account already deleted.
   - Audited as `account.deleted` or `account.deletion_requested`, with a required reason.
   - The AI helper can explain it and can never do it.
   - A member who used Sign in with Apple must remove Wassla in their Apple settings themselves: staff have no
     Apple code (Apple TN3194). The page says so.
2. **A past trip no longer blocks a deletion.** The stored status of a journey never moves past "active", so
   anyone who had ever published a trip could never delete their account. A trip now blocks only while a departure
   is still to come. A parcel on a trip that has left is an open delivery, which blocks as before.
3. **Old private files go by themselves.** The hourly pass (`core/retention.py`) now also deletes parcel photos
   that were uploaded and never posted, after 48 hours or as soon as the account is deleted, and a ticket nobody
   reviewed, 90 days after its departure. The command `purge_staged_parcel_media` and the switch
   `RETENTION_MEDIA_HOURS` are removed: the command ran only where `RETENTION_ENABLED` was turned on.
4. **An unpaid parcel closes 30 days after its deadline** (Ismail, 2026-12-23). Its photos and private proofs then
   follow the 90-day rule. Anything that was paid is refunded in full by the existing path.

## At the next deployment

`infra/vps/vps` no longer calls the removed command, so the script and the image go to the server together.

## Not changed

- What deletion keeps: deliveries, payments, payouts, ID decisions, disputes, exact delivery addresses. That is
  the legal question.
- Database backups keep an erased person until they rotate out. Stored photos are not in the backups.
- No email is sent when staff delete an account: they answer the person's own email.
- No migration.

## Tests that changed, and why

| Test | Old rule | New rule |
| --- | --- | --- |
| `test_sec_media_retention.py`, deleted traveler | An undecided ticket kept its row, stamped as deleted | The row goes with the file, or it would wait for staff forever. A decided one is still stamped |
| `test_r4_parcel_audience.py`, `test_phase8fb_item_photo.py`, unposted photos | Purged by the command | Purged by the hourly pass |

New: `test_account_delete.py`, `test_deletion_after_delivery.py`, `test_unpaid_request_expiry.py`.

## The live server (checked read-only on 2026-12-23)

The database part of a deletion works. Two things around it did not: the storage kept the contents of every
deleted file as a hidden version with no end date, and no automatic backup was enabled. Ismail decided the same
day: hidden files are erased after 7 days, a backup runs every day, backups are kept about 3 months. The public
privacy and deletion pages now say so in three languages, and `infra/vps/README.md` keeps the settings.
