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

## Left as it is

- PDF/A-3 files with embedded documents stay refused.
- A Boost paid too late shows its refund on the Boost page while it is open. The Boost endpoint does
  not report it later; the refund notification does.
- Console gaps that belong to the coming admin redesign are not touched.
