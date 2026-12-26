# Money movement: payments, refunds, payouts, finance console

Covers: how senders pay, how deals get funded, refunds, how travelers are paid out (EUR and DZD), and who can do what in the finance console.
Related files: pricing.md (how the price and commission are set), deliveries.md (deal states, cancellation, delivery code), problems-and-disputes.md (dispute outcomes), admin-console.md (roles, console pages), settings-and-helper.md (Settings page), accounts-and-verification.md (identity checks)

## What currency is money held in?
- EUR is the real currency. Every amount is stored as whole euro cents (1250 = 12.50 EUR).
- The traveler accepts EUR, DZD or both for future deals. Stripe collects and pays out in EUR. Chargily collects in DZD and the traveler is paid in DZD manually. DZD collection and payout use the same frozen rate against canonical EUR cents.
- A traveler can carry a paid parcel only if they can be paid in the currency the sender paid in: a card (EUR) request needs a traveler who accepts EUR payouts; a Chargily (DZD) request needs one who accepts DZD payouts. Otherwise proposing or accepting is refused with `payment_currency_not_accepted`. A traveler with no payout method chosen yet is asked to choose one (`payout_preference_required`).
- Conversion: `EUR cents x rate / 100`, always rounded UP to a whole dinar. Example: 12.00 EUR at rate 150 DZD per EUR = 1800 DZD. 12.34 EUR = 1851 DZD (1851.00 exactly, no rounding needed here); 10.01 EUR at 150.25 = 1504.0025 so 1505 DZD.
- The rate is a setting: Settings > "Chargily exchange rate" card, field "DZD for €1" (up to 6 decimals) with a required "Rate source or reason". Stored key `payments.chargily.eur_dzd_rate_micros`, shown read-only as "Chargily EUR→DZD rate". Seeded value 150 DZD per EUR is a placeholder; staff must set it. Enter 100 to 500 DZD per euro. The console asks staff to check the old and new rates again when the change exceeds 10%.
- The rate is frozen on each payment attempt when checkout starts. Changing it later changes nothing already started. The traveler's DZD payout amount is also frozen when the deal is funded (see the DZD payout section for which rate).
- Smallest Chargily charge: 75 DZD (setting `payments.chargily.min_amount_dzd`, no console form). Below it the server refuses with `amount_below_provider_minimum` and the app shows Chargily as "Below this method's minimum".
<!-- src: finance/money.py, finance/policy.py, finance/services.py settlement_amounts -->

## What does a sender pay in total?
- The sender pays the traveler's fixed reward plus the platform commission on top. Commission is 25% (`commission_rate_bps` = 2500), rounded up to the cent. The whole amount is paid before the request is published.
- Example: reward 8.00 EUR gives commission 2.00 EUR, sender total 10.00 EUR. Reward 8.01 EUR gives commission 2.0025 so 2.01 EUR, total 10.02 EUR.
- The traveler is paid the full reward (plus the whole Boost, if any). The commission stays with the platform.
- The sender prepays a Boost on the posting rail at its frozen exchange rate. Commission is added on top (seed 25%, `boost.commission_rate_bps`). Only a confirmed payment increases the reward or rank. See pricing.md.
<!-- src: core/business_settings.py calculate_offer_economics, core/migrations/0003,0010 -->

## What payment obligations ("orders") exist?
Each obligation is a payment order in EUR with a purpose:
| Purpose | Meaning |
|---|---|
| `posting_deposit` | Posting payment: the whole fixed price (traveler reward + Wassla fee), paid before the request is published |
| `deal_balance` | Total due at acceptance, credited with the available posting payment and every paid Boost |
| `boost` | One increase in traveler reward plus the increase in rounded commission, charged after publication |

Order fields staff see: amount owed, credited (covered by the posting payment, no new cash), paid (cash captured), refunded. Outstanding = owed - credited - paid. The database refuses over-collecting and refunding more than was captured.

Order statuses: `pending`, `partially_paid`, `paid`, `refund_pending`, `partially_refunded`, `refunded`, `cancelled`. New checkouts are only possible while `pending` or `partially_paid`.
<!-- src: finance/models.py PaymentOrder -->

## What is the posting payment and how much is it?
- Every request for delivery has one posting payment for the whole fixed price: the traveler's fixed reward plus Wassla's fee. There is no deposit, no percentage, floor, ceiling or chosen amount, and no payment timing setting.
- Creating a request always starts it at `awaiting_deposit` (shown "Payment needed") with one payment order whose purpose is still stored as `posting_deposit` (shown "Posting payment" in the console). The sender pays the full amount. Provider confirmation opens an unrestricted request. A flagged parcel stays private in `pending_approval`. Staff approval publishes it and rejection returns the full amount including fees to the original payment source (`approval_rejected`). The sender cannot choose another amount.
- The server computes the fixed price for the parcel's route, weight, size and dates and freezes it on the posting order (`terms_snapshot["posting_price"]`) when the order is created. A later settings change, a deadline change or a Boost never recomputes it.
- Acceptance credits the available posting payment and all paid Boosts once. The posting payment is reduced for any earlier staff refunds, including those in progress. A credited DZD payment fixes the balance and payout rate.
- If the sender cancels before acceptance, or the request is unmatched and refunded, all remaining posting and Boost payments come back, fees included (a card refund is automatic; a Chargily refund waits in the manual refund queue). When the deadline passes unmatched, the sender is notified and has 7 days to choose a new deadline or cancel for a full refund; with no choice the "Deadline check and refund" job (`deposit_expiry_refund`) expires the request and refunds it in full (refund reason `deposit_expiry`, shown "Request expired unmatched").
- A traveler can carry the parcel only if they can be paid in the currency the sender paid in (`payment_currency_not_accepted` otherwise). There is no fee-only cross-currency credit.
- Old deposit settings keys (`payments.timing_mode`, `payments.posting_deposit.*`) stay in old settings versions and are no longer read.
<!-- src: finance/services.py ensure_posting_deposit_order/apply_posting_deposit_credit, finance/jobs.py handle_deposit_expiry_refund, matching/posting_pricing.py -->

## How does a sender pay (card, Chargily, guest)?
- Pay screen lists rails from the server; the app never sends an amount or currency (the server rejects that with `client_supplied_amount_rejected`).
- Stripe: pays in EUR, card (Visa, Mastercard, others). Chargily: pays in DZD, Algerian cards (CIB, Edahabia). The rail decides the currency; there is no Stripe-in-dinars.
- Tapping pay opens the provider's hosted page. Coming back from it is NOT proof of payment: the app shows "Checking your payment" and re-reads the order from the server (9 checks spread over about 1.5 minutes: 3, 3, 5, 5, 10, 10, 20, 20, 20 seconds), then offers "Check again". Only the provider's confirmation (webhook or reconciliation) marks it paid.
- Only one open checkout per order. Starting again with the same rail, amount and payer resumes the open one ("A checkout is already open"). Switching rail or amount cancels the old attempt with failure code `superseded`.
- Checkout attempt lifetime: 3600 s = 1 hour (setting `payments.checkout.attempt_ttl_seconds`, allowed 5 min to 7 days). A safety check against the provider runs 5 minutes after expiry.
- Rail availability reasons shown to sender: "Not available yet" (no credentials), "Temporarily switched off", "Not ready yet" (bad configuration), "Not taking new payments right now" (new checkouts off), "Below this method's minimum". If none: "No payment method available ... Nothing has been charged".
- Two Chargily switches: `payments.providers.chargily_enabled` removes it from the list; `payments.chargily.new_checkouts_enabled` stops new checkouts only while webhooks, reconciliation, refunds and history keep working (the incident switch). Same idea for `stripe_enabled`. A `mock` rail exists for tests only (`mock_enabled`, must be off in production).
- The shipped seed settings have both rails and new Chargily checkouts switched OFF (and automatic Stripe payouts off). The live values are on Settings > "Provider availability" (admins can change them: "Accept new Stripe payments", "Allow Chargily", "Accept new Chargily checkouts"; reason required).
- Environment safety: each payment records TEST or LIVE mode; mismatches are refused.
<!-- src: finance/services.py start_checkout, finance/providers/__init__.py, mobile checkout_section.dart, l10n, core/migrations/0008 -->

## What are the payment attempt statuses?
`created` (row made), `checkout_pending` (provider page open), `processing`, `succeeded`, `failed`, `expired`, `cancelled`. Open = created/checkout_pending/processing; the others are final. A truly failed attempt (not an expired or cancelled one) emails the order owner, and also the guest payer if a guest paid. App wording: "Payment didn't go through" / "Nothing was charged. You can try again or use a different method."
Unapplied payment: money captured that no order could take (for example the order was closed meanwhile). It is refunded in full automatically (refund reason "Payment could not be applied") and shown in the Payments attention queue.
<!-- src: finance/models.py PaymentAttempt, refunds Reason -->

## How does a guest (someone else) pay?
- The order owner creates a payment link (app: "Someone else can pay", "Create payment link"). The payer needs no account.
- One live link per order; creating a new one revokes the old. Link lifetime 3 days (259,200 s, setting `payments.guest.link_ttl_seconds`, 10 min to 30 days).
- The guest sees only amount, currency and a generic purpose. No access to delivery, chat, disputes or personal details. The guest gives an email for the receipt and refund notices (required only when Wassla's transactional email is switched on).
- Only the order owner can create or revoke a link. Only the guest-capable rails are offered. The owner sees "Someone is paying now" while a guest checkout is open; the link cannot be revoked then ("Someone is paying with this link right now, so it cannot be revoked."). App states: "Payment link ready", "Someone is paying now", "This payment link has expired", "This payment link is no longer active". Invalid link for the guest: "It may have expired, been cancelled, or already been paid."
- Staff cannot see or re-create the link; only a hash is stored. The owner cannot see it again either ("For security it can't be shown again."); they create a new one, which stops the old one.
<!-- src: finance/services.py create_guest_link etc., models GuestPaymentLink, l10n guest* -->

## When is a deal "funded"?
Normally the deal is funded on acceptance. A shortfall after a staff refund can leave a balance for the sender to pay during the grace period (seeded 3600 seconds, setting `payment_grace_seconds`). Once fully covered, the deal moves to funded, exact locations unlock and the ledger records the traveler and platform shares. The traveler payout includes the full Boost.
New deal funding waits for payout profiles and the traveler's explicit currency choice, including when the posting payment credit could cover it fully. The server offers only rails that can pay the traveler in the currency the sender paid in, and checks the current choice again when it applies a capture. A genuine incompatible capture is recorded once and refunded on its original rail. If the grace time runs out unpaid, the deal expires and the request reopens with its posting payment still available.
<!-- src: finance/services.py _fund_deal_if_covered, payout_snapshots.preflight, core/policy_display -->

## Who can request a refund and for what reasons?
- Only staff with capability `issue_refunds` (Finance and Super Admin) can request a refund by hand: Finance > Payments, open a succeeded payment, "Request refund". Form: "Refund amount (€)" (min 0.01), "Reason", plus the tick-box "I understand the provider may receive this refund request immediately." Only Administrative refund (`admin`) is offered for a standalone request. Each request has its own identifier. Staff can only refund uncommitted money here. For money already backing a delivery, use cancellation or dispute resolution. Users cannot request refunds themselves; refunds also start automatically from the platform.
- Reasons: Request expired unmatched (`deposit_expiry`), Sender cancelled before acceptance (`sender_cancelled`), Payment could not be applied (`unapplied_payment`), Unused part of a posting payment returned (`deposit_unused`; the automatic refund of the part of a posting payment its deal did not need), Deal cancelled before funding (`deal_cancelled`), Administrative refund (`admin`), Deal cancelled after funding (`deal_cancelled_funded`), Dispute resolution (`dispute_resolution`), Verified no-show (`no_show`), Refused parcel was different (`parcel_refused`).
- Only a `succeeded` payment that an order took can be refunded ("Only a succeeded attempt can be refunded.").
- Partial refunds are allowed. Total refunds on one payment can never exceed what it captured: "A refund cannot exceed the captured amount." Money already reserved for a traveler payout cannot also be refunded: "This capture is reserved for a Traveler payout and cannot also fund a refund of this size."
- Asking twice for the same payment and reason returns the existing refund (no double refund).
- Every manual action is written to the audit log.
<!-- src: finance/services.py request_refund, admin_panel/console_forms.py RefundRequestForm, staff_actions.py -->

## What are refund statuses and how do they settle?
Statuses: `pending`, `processing`, `succeeded`, `failed`.
- Stripe: the refund is sent to Stripe right away. Provider unreachable: retried with growing waits (1 min, doubling, at most 6 h apart). After 8 tries it is flagged for staff to check, but staff must not send money while Stripe may still complete it. A refund the provider reports as still pending is re-checked after 5 minutes.
- Chargily has NO refund API. Its refund stays `pending` until staff send the money back outside Wassla (bank transfer) and record it. Re-checked every 6 hours.
- A provider refusal does not cancel the sender's right to the money: it stays pending and Wassla retries every 6 hours. Before paying a refused card refund by hand, staff must first take it over ("I will send it by hand" with a reason), which stops automatic retries.
- Manual settlement: open the refund (Finance > Refunds, or Payouts, Stopped tab, when the finance dashboard flag is on). Only settle when the page offers the form (Chargily, or a card refund whose provider state is failed, canceled, unsupported or taken over by hand, with no open or lost card dispute). Enter the exact amount sent in EUR cents or whole dinars, "Settlement reference" (required, max 128 chars), optional "Note", tick "I confirm the refund was sent outside Wassla and the reference is correct." Needs capability `settle_manual_refunds` (Finance, Super Admin). Without a reference: "A manual refund settlement requires a reference."
- Order status follows: refund in progress = `refund_pending`; some back = `partially_refunded`; all back = `refunded`.
- Sender gets refund status emails (pending / done).
<!-- src: finance/services.py _settle_refund_with_provider, settle_refund_manually, providers/chargily.py -->

## What refunds happen when a deal is cancelled or disputed?
- Before funding: any captured money is refunded; orders cancelled.
- After funding, sender cancellation: more than 24 h (86,400 s) before agreed pickup gets everything back (exactly 24 h or later counts as late). Inside that cutoff the traveler gets 25% of the base reward (`sender_late_compensation_bps` 2500, rounded up, boost not counted) capped at 15.00 EUR (1500 cents); Wassla keeps its base service fee (`sender_late_platform_fee_bps` 10000 of it, boost commission excluded); the rest goes back to the sender. The owner fixed this split on 2026-12-03. These are stored settings shown read-only in Settings > "Lifecycle guardrails"; no console form changes them. They are copied onto each deal at funding. See deliveries.md for who can cancel.
- Dispute resolution: an admin enters a "Sender refund (€)" and optionally a "Traveler payout (€)". The three shares (sender, traveler, platform) must add up to what was collected, and money already paid out cannot be clawed back. If no traveler payout is entered, the remainder not returned is shared between traveler and platform in the original ratio (`partial_split_fee_mode` proportional). If a traveler payout is entered, the platform keeps whatever remains (a negative remainder is refused). Refunds are taken from the balance order first, then the posting payment. Example: collected 10.00 EUR (reward 8, fee 2), sender refund 4.00 leaves 6.00; traveler gets 6 x 8/10 = 4.80, platform 1.20.
- Errors: `settlement_refund_out_of_range`, `settlement_payout_out_of_range`, `settlement_exceeds_paid_out`, `settlement_does_not_reconcile`.
<!-- src: finance/settlement.py, core/migrations/0006 -->

## How does a traveler get paid? The overall path
1. Funding creates the payout (status `not_eligible`). Its rail is fixed then, from the traveler's payout preference and the currency the sender paid in. A traveler who cannot be paid in that currency cannot carry the parcel (`payment_currency_not_accepted`).
2. Delivery confirmed by the delivery code starts the 48-hour protection window (172,800 s, setting `payments.payout.protection_window_seconds`, 2 to 30 days).
3. A release check runs when protection ends. All must hold: delivery confirmed, protection window passed, the funded arrival floor passed (the agreed arrival time frozen at funding; payout waits for the later of this and protection end), no active dispute, balance fully paid with nothing refunded or being refunded, no finance hold, payout method usable.
4. If all pass: `eligible`. If setup is missing: `blocked`. If a dispute is active: `frozen`.
5. EUR: paid automatically (if enabled). DZD: a Finance person sends the dinars by hand.
6. The deal is marked completed once protection ends cleanly; the payout then lives on its own.
Nothing here is client-side; the app only displays server state.
<!-- src: finance/payout_release.py, payout_snapshots.py, deals/arrival.py -->

## What are the payout statuses?
| Status | Meaning |
|---|---|
| `not_eligible` | Protection window or other release condition not yet met |
| `eligible` | Released, waiting for the rail (EUR: automatic; DZD: waiting for Finance) |
| `scheduled` | EUR: reserved for execution. DZD: claimed by a Finance operator |
| `processing` | Money instruction committed; EUR with provider, DZD transfer in progress |
| `sent` | EUR: bank payout in transit. DZD: operator says the transfer is sent, settlement not confirmed |
| `paid` | Done and recorded in the ledger |
| `blocked` | Cannot progress; see block reason |
| `failed` | Attempt failed or bank returned it; traveler still owed |
| `frozen` | An active dispute holds the money |
| `cancelled` | Closed, no payout |
A paid payout can go back to `failed` only on a genuine bank return. A freeze cannot recall money already committed externally; the note records the exposure for recovery review.
Traveler-app wording: Awaiting delivery, Protection period, Awaiting release, Payout ready, On the way, Payout sent, Paid, Needs attention, On hold ("A dispute is open on this delivery, so the payout is on hold until it's resolved.").
<!-- src: finance/models.py Payout, payout_domain.py TRANSITIONS, payout_mobile.py, l10n -->

## What are the payout block reasons?
- `payout_preference_required`: traveler has not chosen a payout method; nowhere to send.
- `payout_setup_required`: method chosen but not ready (EUR account not verified, or DZD profile not approved).
- `fx_snapshot_missing`: DZD amount cannot be fixed without a rate (rate missing at funding).
- `funding_route_unavailable`: an existing payment source is incompatible with the route or its required funding setup. Every applied source that funds a payout must match its rail, currency, mode and, for DZD, frozen rate. A posting payment can only fund a traveler who is paid in its currency (`payment_currency_not_accepted`); a credit larger than the deal's platform total still refuses.
- `provider_mode_mismatch`: payout account is in a different TEST/LIVE mode.
- `funding_mode_unknown`: old payment with unknown TEST/LIVE mode.
- `legacy_instruction_required`: old payout from before versioned instructions; not settled by this system.
- `payout_below_minimum`: EUR payout under 1.00 EUR (100 cents; deployment setting, minimum 1 cent); held as a treasury hold, retried later.
- `connected_balance_pending`: money reached the traveler's Stripe account but is not yet available to pay out; waits.
- Traveler-facing reasons: payout setup required, profile under review, profile needs attention, on hold, dispute open, attempt failed, bank payout returned, country not supported for Stripe EUR payouts.
- Finance holds (kinds: dispute, provider_dispute, fraud, refund, compliance, treasury, manual) also stop a payout; clearing a hold returns it to where it was.
<!-- src: payout_snapshots.py, payout_execution.py, console_manual_presenter.py BLOCK_REASONS/HOLD_REASONS -->

## What happens if Finance cancels an unsent manual payout?
- The traveler remains owed the full amount. The console cancels the attempt, releases the reserved funding and returns the payout to Eligible. Paying it later requires a new instruction.
- If the attempt was incorrectly marked Paid, a linked ledger entry reverses the posting. The original posting, receipts and audited reason remain on record.
- This action cannot recall a bank transfer. Never use it if money left the account or if the transfer could still execute. It does not apply to Stripe payouts.
<!-- src: payout_manual.py cancel_unsent, ledger.py record_payout -->

## How does the EUR payout (Stripe Connect) work?
- After retirement, the traveler confirms the replacement account on each eligible payout. Independent Finance staff review the masked accounts, holder country, readiness and confirmation time, then enter a reason. A routine daily check keeps the same consent. Approval refreshes stale readiness and verifies both destinations and the amount again. The helper cannot approve it. Approval keeps the original amount and release rules. A hold, stale confirmation or transfer already in progress prevents a move.
- An old bank update cannot undo a paid payout. Finance needs a verified bank reversal to treat a paid payout as returned. A return leaves the original transfer in place.
- Changing payout setup (choosing a payout method, the DZD profile and its proof, Stripe onboarding, refresh and dashboard) needs a confirmed email since L18A: otherwise `email_verification_required`, nothing saved. Reading it does not. Reason: someone who opened an account under another person's email must not leave a payout method behind for the real owner to inherit.
- When payout setup cannot be changed, the Payout methods read still shows the saved choice and history, offers no button, and names the reason; a direct change is refused with the same code: `payout_profiles_disabled` (deployment flag off), `payout_traveler_required` (sender-only, deactivated or banned account), `email_verification_required`, `stripe_connect_unavailable` (EUR onboarding off), `stripe_connect_no_countries` (EUR on, no country enabled), `payout_country_unsupported` (that country not enabled; use DZD), `payout_evidence_unavailable` (private cheque store missing or down: no DZD form, choosing DZD still works), `payout_setup_in_progress` (a Stripe account is being created: the EUR country and EUR on/off wait, and "continue setup" finishes it). A Stripe outage is `stripe_connect_provider_error`, nothing changed.
- Traveler sets up a Stripe connected account (Profile, Payout methods, "Set up EUR payouts"), declares the legal country of the account. Allowed countries are FR, DE, ES, PT, GB, US, CA at most (euros for the first four; Stripe converts the euro transfer into pounds, US dollars or Canadian dollars for a UK, US or Canadian account, and the bank payout is in that currency while the ledger stays in euros), and only those the deployment lists as enabled (empty by default). Algeria is deliberately not allowed; those travelers use DZD ("If your country is not listed, use DZD payouts.").
- Two steps: (1) platform Transfer moves EUR into the traveler's Stripe account; (2) Stripe bank payout to their IBAN. Traveler counts as paid only when the bank payout is `paid`. A failed bank payout is retried by creating another bank payout, never a new Transfer.
- Automatic execution needs ALL: deployment flags (payout profiles, Stripe Connect, Connect payouts on) AND the setting `payments.payout.auto_stripe_enabled` (seeded false). Otherwise payouts wait (checked every 6 h). No manual "Pay" button exists on this rail.
- Account readiness is re-read before sending (reused up to 15 min). Not ready: deferred, retried.
- Unknown outcome (timeout) is never resent blindly; the same idempotency key is replayed within 23 h or Finance investigates.
- Staff must have `retry_payouts` and `view_payouts`, give an audited reason and have no part in the delivery. Only staff can retry after a bank rejection. Retry only on a `failed` bank payout with a completed transfer, no Finance hold, nothing unknown, no live bank payout. Errors: "Only a failed bank payout can be retried.", "A Finance hold is active.", "This payout changed while the page was open."
- Bank payout stages: planned, committed, unknown, pending, in_transit, paid, failed, canceled, returned.
<!-- src: finance/payout_execution.py, payout_accounts.py, config/settings/connect.py -->

## How does the DZD manual payout work?
- Traveler adds: first and last name, CCP account number (1 to 20 digits), CCP key (2 digits), RIP (20 digits), and a clear photo of the full crossed cheque. Must be in the traveler's own name. Applies to future payouts only; funded payouts keep their original destination.
- Review (Finance and Super Admin; needs `review_payout_profiles`, `view_payout_sensitive` and `view_payout_evidence`): Finance > "Payout methods". The cheque photo must be fully uploaded ("Full crossed cheque evidence required."). Outcomes: approved; needs attention (traveler asked to correct and resubmit); rejected ("This CCP account was not accepted for payouts. Submit a different account in your own name."). Approval needs a current identity attestation ("Current attested identity required.", see below). If the account name does not match the attested identity, approval needs an explicit "accept name difference" tick, else it is recorded as needs attention.
- Showing the real CCP/RIP numbers needs `view_payout_sensitive` and is audited. Numbers are encrypted; console shows only last four digits otherwise.
- Operator steps on the payout's "Manual DZD payout" page: "Claim and prepare transfer" (reserves source funds; one operator owns it) -> "Start the transfer" (commit) -> send the dinars outside Wassla -> "Record transfer evidence" (JPEG, PNG or WebP image, at most 8 MiB, plus an attestation tick; tick "The receipt proves the transfer completed" to record settlement as well) -> payout `sent` then `paid`. Only the claiming operator can continue. "Release the claim" works only before the transfer is started. Receipts are never replaced; a correction needs a new upload. "Reveal payout details" shows the CCP data (audited).
- Needs capabilities view_payouts, retry_payouts, view_payout_sensitive, view_payout_evidence, and the deployment flag PAYOUT_DZD_EXECUTION_ENABLED (off by default: "Manual DZD execution is disabled.").
- DZD amount = frozen EUR amount x frozen rate rounded up (see first section). Example: payout 8.00 EUR at 150 = 1200 DZD. If the sender paid by Chargily, the rate is that attempt's rate; if by Stripe, the setting rate at funding.
- Console refusals: "Another operator has already claimed this payout.", "Reviewed profile and crossed cheque are required.", "Delivery, protection or hold gate prevents progression.", "Committed instructions require recovery review." (if no money left, use "Cancel unsent payout" instead; a hold blocks it).
- Marking paid writes the ledger entry discharging the traveler payable.
<!-- src: finance/payout_manual.py, payout_profiles.py, payout_manual_profiles.py, console_manual_payout.py -->

## How do manual EUR payouts work?
- Travelers whose bank is in a country Stripe Connect cannot pay to (AE, TR, CN, QA, SA, MA, TN) can receive EUR earnings by manual bank transfer. The sender pays by card in EUR as usual; the money stays with Wassla and staff send the exact EUR amount by international bank transfer. There is no conversion and no FX snapshot.
- Setup: the traveler chooses EUR payouts and a manual country, its `method` becomes `manual` (rail `manual`, currency EUR) while Stripe countries keep `stripe_connect`. They submit first and last name, bank country, IBAN (or a 6-34 character account number where the country has no IBAN, such as CN or MA), SWIFT/BIC, bank name and a bank account document (image or PDF, purpose `account_document`). The app states that Wassla pays the sending fee and the traveler's bank may charge a receiving fee.
- Review uses the same "Payout methods" queue and the same approval, identity attestation, name comparison and audited reveal as DZD; EUR profiles show the bank document and mask only the last four of the IBAN/account. Revealing the holder, IBAN/account, SWIFT/BIC, bank name and bank country needs `view_payout_sensitive` and writes `payout_profile.revealed`.
- The payment policy switch `payments.payout.manual_eur_enabled` (seeded true, editable in Business settings with audit) is read at the moment of the action. Off: new manual EUR setups and new funding onto a manual EUR method are refused with `manual_eur_payouts_disabled`; staff can still pay out already-funded manual EUR payouts.
- Execution uses the same manual payout page and workflow as DZD (claim, start, receipt, settlement), but EUR is not gated by PAYOUT_DZD_EXECUTION_ENABLED. The instruction reads "Send by international bank transfer in EUR; Wassla pays its sending fee (SHA)". Amounts in the console show the euro figure with € and the DZD figure with DZD.
- Funding accepts a manual EUR method for Stripe EUR payments; the snapshot stores method `manual`, currency EUR, exponent 2, no FX, the frozen profile revision, and blocks on `payout_setup_required` until the profile is approved. Stripe transfer execution never picks a manual EUR payout.
<!-- src: finance/payout_profiles.py, payout_manual_eur.py, payout_snapshots.py, payout_manual.py, console_manual_payout.py, console_manual_presenter.py -->

## What is a payout identity check?
Before a DZD profile can be approved, a reviewer with `attest_payout_identity` (Trust / Verification, Super Admin) must be assigned, and records the traveler's legal given and family names from an approved ID verification (KYC, not expired). Name comparison is only an aid: results consistent, review (alias/spelling/script difference) or mismatch; a human always decides. Only the attesting reviewer can revoke an attestation. If the ID expires or the attestation is revoked or replaced, the profile approval stops counting for new payouts (an already funded payout may keep its original approval unless revoked).
<!-- src: finance/payout_profiles.py, payout_identity.py, payout_manual_profiles.py -->

## Which console pages exist for money and who can open them?
All are in the console's Finance menu (path under the console).
| Menu line or tab (path) | Purpose | Capability |
|---|---|---|
| Finance overview (finance/dashboard) | Landing: liabilities, health, integrity | view_finance_summary + flag |
| Payouts, By Stripe tab (finance/payouts-hub) | Payout queues | view_finance_summary + flag |
| Payouts, By hand tab (finance/manual-dzd) | Manual DZD and EUR payouts waiting for a person | view_finance_summary + flag |
| Payout methods, Paid by hand tab (finance/payout-reviews) | DZD payout profile queue | review_payout_profiles (always shown) |
| Payouts, Stopped tab (finance/exceptions) | Refund and dispute exceptions | view_finance_summary + flag |
| Accounting, Summary tab (finance/reconciliation) | Integrity checks | view_finance_summary + flag |
| Accounting, Exports tab (finance/exports) | CSV: transactions, commissions, payouts | export_finance (always shown) |
| Payments (finance/payments) | Every payment attempt; reconcile, resolve, refund | view_payment_attempts or view_payment_orders |
| Refunds (finance/refunds) | Refund list | issue_refunds or settle_manual_refunds |
| Payouts, All tab (finance/payouts) | Raw payout list and detail | view_payouts |
| Payout methods, Stripe accounts tab (finance/payout-accounts) | Stripe account state | view_finance_summary |
| Accounting, Ledger tab (finance/ledger) | Double-entry records | reconcile_finance |
"+ flag" = only when the deployment flag `FINANCE_DASHBOARD_ENABLED` is on (default off; the page then answers "not found"). When that flag is off, those lines and tabs are not in the menu. Background jobs are under Administration > Background jobs (system/jobs; view_scheduled_jobs or view_operational_incidents). Payout identity checks are the Names for payouts tab of IDs and tickets (attest_payout_identity).
Payments search: tracking number, order reference, payer email, guest email, provider payment id. "Attention" filter shows items needing action.
<!-- src: admin_panel/console_urls.py, console_views.py, admin_panel/console_menu.py, finance_dashboard.py -->

## Which roles may do which finance actions?
Roles: Ops, Support, Finance, Trust / Verification, Super Admin (all codes).
- Finance: `view_payment_orders`, `view_payment_attempts`, `view_provider_events`, `view_payouts`, `issue_refunds`, `settle_manual_refunds`, `settle_payouts`, `reconcile_finance`, `view_scheduled_jobs`, `export_finance`, `view_finance_summary`, `view_payout_sensitive`, `view_payout_evidence`, `review_payout_profiles`, `manage_payout_holds`, `retry_payouts`, `resolve_disputes`.
- Trust / Verification: `attest_payout_identity`, `manage_payout_holds`; no refunds or payout settlement.
- Ops, Support: no payment, refund or payout capabilities. (Ops and Trust can record a no-show, and Support can manage cancellations; those flows may start refunds automatically.)
- Super Admin: every capability.
- Exports and some actions need the staff two-step sign-in (see admin-console.md).
<!-- src: admin_panel/permissions.py ROLE_PERMISSIONS -->

## What do reconciliation and the money jobs do?
- Reconcile payment (Payments, open a payment that is not succeeded or is unapplied, "Retry reconciliation", page "Retry payment reconciliation"; needs `reconcile_finance`; "Reason for reconciliation" and the tick "Queue provider/refund reconciliation. This does not mark the payment paid."): queues a check against the provider. It never marks a payment paid by itself.
- "Resolve attention item" (page "Resolve payment attention item", `reconcile_finance`): archives it as resolved, dismissed or superseded; history kept. "Unapplied money cannot be dismissed before its full refund succeeds."
- Webhooks: each provider event is stored once (unique id); duplicates are no-ops; results received, processing, applied, ignored, retryable, failed.
- Jobs (durable): deadline check and refund (`deposit_expiry_refund`), payment grace release, attempt expiry, provider reconcile, provider event process, refund reconcile, payout release check, payout execute/reconcile/account refresh/sweep, protection expiry, delivery-code release. Statuses pending, running, succeeded, failed, cancelled; default 8 tries, most payment, refund and payout jobs 32. Failed jobs of kinds deadline check and refund, payment grace release, attempt expiry, provider reconcile, provider event process, refund reconcile and payout release check: only `reconcile_finance` (Finance, Super Admin) can retry or resolve them, with a reason. Other jobs: `manage_lifecycle` (Ops) or `reconcile_finance`.
- Finance dashboard integrity states: "Finance data reconciles", "Reconciled, with a stated limitation", "Finance data does not reconcile" (treat totals as unreliable). Modes TEST, LIVE, Legacy/unknown are reported separately.
<!-- src: finance/operations.py, admin_panel/staff_actions.py FINANCE_JOB_KINDS, console_views.py payment_detail, console_forms.py, finance_dashboard_labels.py -->

## Is there a wallet?
No. All money uses orders, attempts, refunds, ledger and payouts. Do not tell users they have a wallet balance.
<!-- src: finance/models.py -->

## Not covered here
- Live values of settings (current rate, provider switches): the code only has the shipped defaults; the live values are on the Settings page.
- Which Stripe Connect countries are enabled in production (deployment setting).
- Provider fees (Stripe/Chargily charges to the platform) and whether sender pays any: not found in code.
- Detailed ledger account postings per event (accounts: provider clearing, sender deposit, deal funds, traveler payable, platform commission, connect funds, payout in transit).
- Export column layouts and date limits.
- Chargily bank-transfer refund timing for the sender.
- Boost payment rules in depth (see pricing.md / boosts file).
