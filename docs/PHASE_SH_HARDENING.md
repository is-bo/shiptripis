# Phase SH: hardening before the release

Asked by Ismail on 2026-12-23: tighten the server, the console and the money rules before the next release.

## What changed

**Server**

- The public proxy limits the size and duration of a request (1 MB, except the upload routes), refuses paths
  with a dot segment, and runs the current Caddy, pinned by digest. CI validates with the same image.
- The firewall script limits open connections per address. Every service restarts by itself until stopped.
- An image is refused above 25 megapixels, and one process decodes one image at a time.
- A realtime connection needs a live sign-in, closes within 30 seconds of the sign-in's end, and a member keeps
  at most five per service (the oldest closes).

**Money**

- A payment the bank has taken back, or may take back, funds no delivery, and staff cannot send its refund by hand.
- Banning a traveler holds their unsent payouts; restoring the account, or a Finance decision on the payout,
  releases them. The audit row counts them.
- A city changed after paying is refused (`route_too_far`) above the limit of addendum section 30.

**Staff console**

- The technical account page adds and deletes nothing and sets no password; the email and the "verified" flags are
  read only. An account named in the audit log cannot be deleted from the database.
- Inviting staff, sending a new link, and opening or closing a staff account ask for a fresh code. What was typed in
  the invitation is kept.
- The console sign-in has an attempt limit (10 per email, 20 per address, in 15 minutes) and logs refusals.
- A password change or reset stops the person's AI helper keys and drops a second step that was never confirmed.
- Preservation orders show in the audit log only to those who may place one. Staff do not receive the evidence of a
  dispute they are a side of. Export cells stay text whatever separator the spreadsheet uses.

**Members**

- The app's password sign-in answers a staff account as a wrong password.
- A price check answers only for a trip the sender could find; a proposal to a closed trip answers
  `journey_not_active` and nothing more.
- A block between two members also hides the trip page and its reviews.
- `GET /api/locations/<id>` answers for the member's own places and the shared airports, like the list.
- The traveler of a deal that was called off sees the city again, not the exact address.

## Release steps

- Install `infra/vps/docker-firewall.sh` on the server again (`bootstrap.sh` copies it) and restart its service.
- Server and image go together, as always. No new environment value.

## Not changed

- Sign-up still says that an email already has an account (Ismail, 2026-12-23).
- The refund of a payment lost to the bank stays in the to-do list, marked "Do not send this money".

## Tests that changed, and why

- The staff sign-in tests expected 403 `staff_account` for a right password; they now expect the wrong-password answer.
- The tests of the technical page's password form are replaced by one that proves there is no such page.
- The location test expected a coarse answer for someone else's place; it now expects 404.
- The hold-release test opened the bank's dispute before the acceptance; it now opens after it, since held money funds no deal.
- The parcel access test expected the exact address after a cancelled deal; it now expects the city only.
- The ban test's audit row also counts held payouts.
- The VPS integration test opens its realtime connections with a real sign-in.
