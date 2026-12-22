# Audit and design review fixes (2026-12-22)

Fixes from the audit of `codex/wassla-next` and from the review of the new app design, plus the
server data the new screens lacked. One pull request, stacked on #257, #259 and #258. Not deployed.

## Decisions (Ismail, 2026-12-22)

- **Pillow.** `CVE-2026-137940` has no fixed version. CI ignores that one id until there is one.
- **Corrected bank account.** When nothing was sent and the old details were never approved, a manual
  payout moves by itself to the traveler's corrected account once Finance approves it. It moves once.
  Details that were ever approved, even if later withdrawn, never move this way.

## What changed

| Area | Rule now | Where |
| --- | --- | --- |
| Stopped payouts | A payout stopped by a hold or a pending refund when its wait ends is asked again every hour, and at once when any hold clears. | `finance/jobs.py`, `wake_held_payouts` in `finance/payout_domain.py` |
| Own case | Staff cannot prepare, start or confirm the payout of a delivery they are part of, nor approve its bank details. | `finance/payout_manual.py`, `payout_manual_profiles.py` |
| Corrected bank account | As decided above. Approving a replaced submission is refused. | `finance/payout_setup_reconciliation.py` |
| Boost | Not available on a parcel staff have hidden, without saying why. Its money counts in Finance's held and refunded lines. | `boosts/services.py`, `finance/control_plane/queries.py` |
| Disputes | A different decision on a finished dispute is refused. An exact repeat answers quietly, with no second audit row. Notes are required. | `admin_panel/staff_actions.py` |
| Staff access | A password reset ends the AI helper's keys and member sessions. A work-email setting left at the old role's default follows the new role. One failing recipient does not stop the others' alerts. | `accounts/models.py`, `admin_panel/permissions.py`, `staff_alerts.py` |
| PDF files | One check for product proofs and bank documents. Ordinary PDFs pass. Active content, embedded files, forms and encryption are refused, with a clear reason. | `core/pdf.py` |
| Product proof in the app | The reason for a refusal is shown. The draft is kept before the camera opens. The old proof is not used while a new one uploads. | `product_proof.dart` |
| Rollback | The three required columns added to existing tables have database defaults. | `parcels` 0019 and 0021, `trips` 0018 |

## Design review

- The meeting, arrival and accepted pages show the current departure and arrival after a change of
  times (`legTime` in `trip_position.dart`). The server moves the pickup window it sends by the same
  amount; the stored snapshot, and the earliest payout date it sets, never change.
- The trip page says "Meet by" with day and time: that hour is a limit, not an appointment.
- Photo reads have their own limit, 120 a minute (`DRF_MEDIA_READ_THROTTLE_RATE`). Uploads keep theirs.
- A photo or a price that cannot load says so and offers to try again. Each of several items can be
  deleted. Medicine, food and beauty have their own icons.

## Server data for the new screens

| Where | Added |
| --- | --- |
| Delivery list | country codes, the legs that carry the parcel with current times, item photo id, and the other person's rating, completed deliveries and verified tick |
| Public parcel cards | item photo id, for signed-in members only |
| Requests to answer | pickup window, deadline, item photo id, time zone of both cities |
| My trips | last confirmed step |

A parcel staff have hidden sends no photo id. A closed account sends no rating, count or tick. Opening
a photo still goes through the same permission check. Each list keeps a constant number of queries.

## Left as it is

- PDF/A-3 files with embedded documents stay refused.
- A Boost paid too late shows its refund on the Boost page while it is open. The Boost endpoint does
  not report it later; the refund notification does.
- Console gaps that belong to the coming admin redesign are not touched.
