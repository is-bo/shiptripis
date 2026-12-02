# O2: a steady offer price, and one offer at a time per traveler (N-05, N-07)

Second-round test findings of 2026-12-02, group O2. Review: "Second-round test findings: review"
(N-05, N-07 sections, decision 4). Built by DeepSeek workers at max effort, planned, reviewed and
integrated by the lead (Opus). Builds on the O-series negotiation (#88). Nothing is deployed by this
change. No database change: migration `matching.0009` only adds two choices (`Offer.Status.SUPERSEDED`,
`MatchEvent.Kind.OFFER_RAISED`) and a help text, so `schema.sql` is unchanged.

## N-05: the price buttons no longer reload the screen

Before, on the last posting step, every tap on − or + hid the minimum and recommended prices and the
"competitive" note, and pushed a progress bar above the totals until the server answered: the screen
jumped on every tap.

Now (`features/requests/request_create_screen.dart`, `design/components/forms.dart`):

- **The minimum, the recommended price and the competitive note stay on screen.** The server's
  minimum, recommended price and deposit do not depend on the chosen price
  (`posting_pricing.quote_posting_price`), so they stay valid while only the price changes
  (`requestQuoteBandIsCurrent`). The note compares the typed price with the recommended one at once.
- **Only the totals refresh**, quietly: they dim while a new figure is on its way (a stale total never
  reads as current), and the progress line has its own reserved space, so nothing moves.
- **Steps of €1** instead of 50 cents; **press and hold** repeats (first repeat after 400 ms, then every
  100 ms) and stops on release, on a drag, when the control is disabled or the screen closes. A screen
  reader still steps once per activation ("Increase by €1").
- **The amount is typed by tapping it**, as before.
- **One quote request** after a 350 ms pause, however many taps or however long the hold; an answer
  for an older price never replaces a newer one (the existing sequence guard, now tested). The server
  still checks the final amount when the parcel is posted.
- On Find Travelers, the offer sheet's button names the price it sends ("Offer €30").

## N-07: a sender cannot approach the same traveler twice for one parcel

### On the server (`apps/matching`)

- **One waiting offer per parcel and trip.** A second proposal while one waits is refused with
  `offer_already_pending` (409) and the `match_id` of the waiting negotiation. Checked under the
  request lock, so two quick taps never make two offers. A waiting offer whose response time has run
  out (its expiry job not yet run) is ended on the spot, the same way the job ends it
  (`offer_deadlines.expire_lapsed_offer`), and the new offer goes through.
- **Raise a waiting offer:** `POST /api/offers/<id>/raise` with `traveler_reward_eur_cents`. Only the
  sender, on their own waiting V1 offer, while the parcel is open; the amount must be strictly higher
  (`offer_not_higher`, with `previous_reward_eur_cents`). The old offer becomes `superseded`, the new one
  waits with a fresh response time, a `offer_raised` event is recorded and the traveler gets one
  notification ("Offer raised"). The match is not touched and nothing is duplicated. The offer's
  `allowed_actions` for the sender are now `raise` and `withdraw`.
- **After a decline, only a higher offer.** When the traveler declined the sender's offer, a new offer
  to the same trip for the same parcel must beat the highest declined amount (`offer_not_higher`).
  After **two** declines the trip is closed to that parcel (`traveler_declined`).
- **"No more offers for this parcel".** When the traveler declines the sender's offer they may tick
  it (`no_more_offers: true` in the decline body); the trip is then closed to that parcel at once. It
  is stored in the decline event's payload, no new column.
- **A different trip or a different parcel is a fresh start.** Counter-offers work as before.
- **Find Travelers rows say what already happened** in a `negotiation` block:
  `{match_id, state: offer_sent | counter_received | declined, amount_eur_cents, can_offer_again}`, and
  a `view_offer` action while an offer or counter waits. `propose_offer` is refused with the reason
  `offer_pending` or `traveler_declined`. Built in a fixed number of queries, never one per row.
- The staff helper's knowledge (`admin_helper/skill/knowledge/deliveries.md`) explains the new rules.

### In the app

- **The traveler's card** shows one line: "Offer sent · €25", "Counter-offer · €28", "Declined · €25"
  (a higher offer is still possible) or "Declined" (closed).
- **The trip sheet's button** is "View offer" while the offer waits, "Answer counter-offer" when the
  traveler countered (both open the negotiation), "Make an offer" with a notice ("Karim declined €25.
  You can offer more.") after a decline, and no button with "This traveler declined this parcel. Choose
  another traveler." once closed.
- **The offer sheet after a decline** opens on the listed price, the chosen reward or the recommended
  one only when that amount beats the declined amount, and opens empty otherwise; it says "Offer more
  than €25", and hides "Use their price" when the listed price is not higher.
- **Negotiation screen:** the sender's waiting offer has **Raise offer**, which opens the price sheet
  empty with the waiting offer named above the field ("Raise your offer", "Send higher offer"); a
  too-low amount is corrected in the field.
  A raised offer shows as "Raised" in the history. When the traveler declines the sender's offer, the
  confirmation has the "No more offers for this parcel" box.
- If the server says an offer already waits (an old list), the app opens that negotiation and says
  "You already have an offer waiting with this traveler" instead of reporting an error.

## Judgment calls (the review's recommendation was followed; Ismail was not asked)

- A raise must be strictly higher, with no minimum step: the server only refuses equal or lower, and
  the app suggests no amount of its own.
- The "amount to beat" after two different declined amounts is the highest one.
- A raise needs no payout currency from the traveler (only accepting does, section 23).
- Returning from a negotiation does not reload the Find Travelers list by itself; pulling to refresh
  does, and every refusal reloads it.
- The posting step's button stays "Post" (its price is on screen above it); only the Find Travelers
  offer sheet names its price on the button.

## Not built

- Quick "+€5" buttons and a suggested raise amount (the review kept €1 steps).
- A limit on how many times a waiting offer may be raised (the server's request rate limit applies).

## Checks

- Backend: `apps/matching`, `apps/notifications` and `apps/admin_helper` suites on PostgreSQL; new
  `test_o2_repeat_offers.py` (one waiting offer, raise, decline rules, no more offers, the lapsed offer,
  Find Travelers block) and the row's frozen key list in `test_phase_j4_find_travelers.py`; ruff
  clean; `makemigrations --check` clean; the migration's SQL is empty.
- App: `flutter analyze` clean; new `o2_offer_price_stepper_test.dart` and `o2_repeat_offers_test.dart`;
  whole suite on Windows (the four known Windows-only "mechanical checks" in `s1a_session_core_test.dart`
  and `s1b_member_boundary_test.dart` aside; CI on Linux is the gate).
- Tests changed to the new rules: the 50-cent step tests now step €1
  (`phase_j7a_request_create_ux_test`, `phase_j7e_combined_acceptance_test`, `l4b_traveler_pricing_test`,
  `phase_j6_ux_acceptance_test`); `test_v1_matching` (a re-offer after a decline must be higher);
  `test_phase_j4_find_travelers` (the row's new `negotiation` key and query count);
  `test_phase_k7d_match_list_projection` and `test_phase2b_contracts` (the sender's actions are now
  `raise` and `withdraw`).
- Screenshots in English and Arabic at 360 px: `docs/screenshots/o2/`.

## Handoff

- Owed after merge: deploy (Ismail's OK), a phone build, and on the phone: tap and hold the price
  buttons, send an offer, open the same traveler again (View offer), raise it, decline as the traveler
  with and without "No more offers", and re-offer.
