# Pricing and fees

Covers: how a delivery's fixed price is built at posting (traveler reward, Wassla minimum, Wassla fee, boost, EUR to DZD display) and which of these settings an admin can change.
Related files: money.md, deliveries.md, trips-and-matching.md, settings-and-helper.md, problems-and-disputes.md

All money is stored in EUR cents. The numbers below are the defaults of the seeded settings; an admin can change some of them (see the last sections). The fixed price is frozen on the posting payment when the request is posted, and every offer carries exactly those numbers, so a later settings change never changes a price already paid.

## What are the main price terms?
- Traveler reward: the fixed amount the traveler earns for carrying the parcel, computed by the server for the parcel's route, weight, size and dates. The sender never chooses it.
- Wassla fee (commission): added ON TOP of the reward. It is not taken out of the traveler's reward. Staff only: the app never shows it. The sender sees one total, the traveler what they are paid (Ismail, 2026-12-25).
- Sender total: reward + Wassla fee. This is the whole amount the sender pays before the request is published.
- Wassla minimum: the lowest reward the formula allows for a given parcel and route. Enforced by the server.
- Suggested price: the formula's price for the posting estimate. It becomes the traveler's fixed reward at posting.
- Boost: extra money the sender adds after publishing. The amount they pick is what they pay; Wassla's fee on it is inside.
<!-- src: backend/monolith/apps/core/business_settings.py, matching/posting_pricing.py -->

## How is the Wassla fee calculated?
- Fee = reward x 25% (2,500 basis points), rounded UP to the next cent. Sender total = reward + fee.
- The 25% is the "commission" setting (Business settings > "Commission and the fixed price" > "Wassla commission (%)"). Changing it affects requests posted from then on only.
- Example: reward 13.33 EUR (1333 cents): fee = 333.25 -> 334 cents. Sender pays 16.67 EUR.
- Example: reward 30.00 EUR: fee 7.50, sender pays 37.50.
<!-- src: backend/monolith/apps/core/business_settings.py, core/migrations/0003_seed_v1_business_settings.py -->

## How is the Wassla minimum calculated?
Server-side, per parcel and route. At posting no journey exists yet, so the distance is the straight-line great-circle distance between the parcel's pickup and delivery catalogue places, with no detour.
1. Chargeable weight = the larger of actual weight and volumetric weight. Volumetric weight = length x width x height (cm) / 6,000 (the volumetric divisor, editable on the console). If no dimensions were entered, volumetric weight is 0. Then rounded UP to the next 0.5 kg step.
2. Distance base price by the distance:
   | Distance up to | Base |
   |---|---|
   | 100 km | 4.00 EUR |
   | 300 km | 6.00 EUR |
   | 750 km | 9.00 EUR |
   | 1,500 km | 12.00 EUR |
   | 3,000 km | 16.00 EUR |
   | 5,000 km | 20.00 EUR |
   | above 5,000 km | 24.00 EUR |
3. Weight part = chargeable kg x 2.50 EUR per kg (rounded up to the cent).
4. Calculated = base + weight part. Minimum = the larger of that and the global floor of 7.00 EUR.
- The detour and urgency amounts below are NOT part of the minimum; they only raise the suggested price.
- Worked example: 3 kg parcel, 30x20x15 cm (volumetric 1.5 kg, so 3.0 kg chargeable), 200 km: base 6.00 + 3 x 2.50 = 13.50 EUR. Minimum = 13.50 EUR.
- Worked example: 1 kg parcel, 50 km: 4.00 + 2.50 = 6.50, below the 7.00 floor, so minimum = 7.00 EUR.
- Worked example: 5 kg parcel measuring 60x40x40 cm: volumetric 16 kg, so chargeable 16.0 kg.
- Select Documents once for the whole envelope. The server adds its configured weight or one marketplace weight step (initially 0.5 kg). For a mixed parcel it adds this once to the other products’ total weights. A child using actual weight needs its own line total.
- The parcel may weigh up to 100 kg in total. Each size measurement ranges from 0.01 to 500 cm. Enter all three measurements together for electronics. An envelope alone takes no dimensions.
<!-- src: backend/monolith/apps/matching/pricing.py, core/migrations/0004_seed_phase2_business_settings.py, parcels/models.py -->

## How is the traveler's fixed reward calculated?
- Fixed reward = minimum x the "Fixed price multiplier" (default 120%, rounded up to the cent) + detour amount + urgency amount, then rounded UP to the next 0.50 EUR, and never below the minimum. The stored key is still `recommendation_multiplier_bps`.
- Detour amount: 0.25 EUR per km of extra distance the traveler must travel (rounded up). 0 at posting time.
- Urgency amount: depends on the slack between the end of the sender's ready window and the deadline: 3.00 EUR if 1,440 minutes (24 h) or less; 1.50 EUR if 4,320 minutes (3 days) or less; otherwise 0.
- Worked example (continuing the 13.50 EUR minimum): 13.50 x 1.2 = 16.20 -> rounded up to 16.50 EUR fixed reward. Fee 25% = 4.13 (rounded up from 4.125). Sender total 20.63 EUR.
- This fixed reward and the fee on top are frozen on the posting payment. A matched route is never repriced; the traveler sees the same numbers on every offer for that request.
<!-- src: backend/monolith/apps/matching/pricing.py, matching/posting_pricing.py -->

## What price does the sender see when posting a request, and what is enforced?
- Before posting, the app sends the route, selected products, size when needed, ready window and deadline to `POST /api/parcels/pricing-quote`. The server returns the sender's total, weights, pricing version and whether approval is required. It leaves out the traveler reward and Wassla's fee.
- The sender sees the total before posting and cannot change it. There is no chosen reward, minimum band or recommendation to edit, and no reward or boost is accepted with the create call.
- Creating a request always starts it unpublished (`awaiting_deposit`, shown "Payment needed") with one posting payment order for the whole total. It opens after payment and any required category approval.
- The price is frozen on the posting payment order (`terms_snapshot["posting_price"]`) when the order is created and is never recomputed: a later settings change, a deadline change or a Boost never changes it.
- Every offer for the request carries exactly the frozen numbers (reward, commission rate, fee, total), recomputed from the posting order's own settings version and checked equal to the amount paid. There is no matched-route minimum: the traveler accepts the fixed reward or declines.
- At posting time no journey exists yet, so the estimate uses the straight-line distance between the pickup and delivery places and no detour. If a place has no coordinates the distance counts as 0, so the minimum falls to the lowest distance band (or the 7.00 EUR floor).
- Urgency at posting is measured from the end of the sender's ready window to the deadline. So a request whose deadline is 24 hours or less after its ready window ends gets the 3.00 EUR urgency amount (1.50 EUR for 3 days or less).
- The route cannot be changed after posting (the price depends on it). The ready window and deadline can, and never reprice.
- If the pricing settings cannot be read, posting prices fail with a 503 (service unavailable).
<!-- src: backend/monolith/apps/matching/posting_pricing.py, parcels/views.py, parcels/pricing_api.py, finance/services.py -->

## Can a traveler set a price on a route?
- No. Travelers never set a price per kg or a minimum per parcel, and Find Travelers has no "Lowest price" sort. Every request has one fixed price.
- Old data: the unused traveler price columns and old deposit/timing settings keys stay until an approved cleanup.
<!-- src: backend/monolith/apps/trips/models.py, core/marketplace_policy.py, matching/posting_pricing.py -->

## How does a proposal and acceptance affect price?
- The sender proposes first, at the fixed price, to one trip; the proposal carries no reward. The traveler accepts or declines. There are no counter-offers and no raises.
- Every offer carries exactly the request's frozen price numbers (reward, commission rate, fee, total), computed from the posting payment's own settings version and checked equal to the amount paid.
- A decline closes that parcel for that trip: the sender cannot propose the same parcel to the same trip again (`traveler_declined`). Another trip or another parcel starts fresh.
- A pending offer shows the confirmed Boost. Each paid increase tells the traveler to review the new total. Acceptance refuses stale amounts with `offer_economics_changed`.
- Offers have a response deadline (setting, default on): 6 hours to answer, never after the pickup time; one reminder 1 hour before. Unanswered, it expires with nothing reserved or charged.
- Acceptance freezes these figures. The posting payment and confirmed Boost payments fund the deal together.
- A traveler can accept only if they can be paid in the currency the sender paid in (`payment_currency_not_accepted`). A traveler with no payout method chosen yet is asked to choose one (`payout_preference_required`).
<!-- src: backend/monolith/apps/matching/v1_services.py, matching/offer_economics.py, finance/services.py, core/marketplace_policy.py -->

## What is a boost, and how is it priced?
- A boost is extra money the sender adds on a request. The amount they pick is what they pay in all: 5.00 EUR picked is 5.00 EUR paid. Inside it is Wassla's fee, at its own rate (default 25% of the traveler's part, separate from the delivery commission), rounded up to the cent. The rest, the "boost" in the console and in the settings, goes to the traveler.
- Smallest boost 1.00 EUR, largest 500.00 EUR (50,000 cents), both the traveler's part: the sender picks between 1.25 and 625.00 EUR. 0 means no boost. Refusals: `boost_amount_below_minimum`, `boost_amount_above_maximum` ("That boost is below the minimum." / "above the maximum.").
- Worked example: reward 24.00 EUR, the sender picks a 5.00 EUR boost. Traveler gets 24.00 + 4.00 = 28.00. Boost fee = 1.00. Sender pays 30.00 (reward + fee) + 5.00 = 35.00.
- Only verified payment activates a Boost. Its ranking lasts while the request is open and before its deadline. Extending the deadline keeps the paid amount for free.
- The sender can only increase the paid Boost while the request is open before its deadline. An equal or lower total, including zero, is refused with `boost_increase_required`. After acceptance the refusal is `boost_request_not_active`, after the deadline `boost_request_expired`, and when switched off `boost_disabled`.
- Each increase uses the posting currency, payment method and frozen exchange rate. The first paid Boost fixes its commission rate. The sender pays the increase plus the difference between the new and previous rounded fees. A failed or pending checkout leaves the old paid amount in place. A provider may refuse a very small increase.
- The sender adds Boost after publication. A paid Boost cannot be cancelled or refunded separately. Cancelling an unmatched request or letting its choice window expire returns the remaining posting and Boost payments including fees.
- Boost history records paid increases, acceptance, funding, release and request closure.
<!-- src: backend/monolith/apps/boosts/services.py, core/phase4_policy.py, parcels/pricing_api.py, finance/services.py, l10n/app_en.arb -->

## How does a boost change ranking, and why can it not bypass compatibility?
- Compatibility (route, capacity, timing, verification, safety) is decided first. Ranking runs only on candidates that already passed; it refuses to rank an incompatible one. A boost cannot make an incompatible request compatible. The app says: "Only travelers who already match your parcel ever see it."
- Ranking weight = boost divided by 5.00 EUR, rounded up, minimum 1, maximum 30. Each weight point adds 25 score points, capped at 200 points total (reached at weight 8, i.e. any boost above 35.00 EUR; 35.00 EUR exactly is weight 7 = 175 points). The base score is about 0 to 1000.
- Boost never touches KYC, capacity, timing or safety.
<!-- src: backend/monolith/apps/core/phase4_policy.py, matching/ranking.py, boosts/services.py -->

## How do the total the sender pays and the traveler receives work with a boost?
- Traveler receives = reward + boost. (field `traveler_total_minor`)
- Wassla receives = reward fee + boost fee. (`platform_total_minor`)
- Sender pays = reward + reward fee + boost + boost fee. (`sender_total_with_boost_minor`)
- The fixed price is paid before publishing. Each Boost is paid before it affects the reward or ranking.
- Cancellation compensation uses only the base reward, not the boost.
<!-- src: backend/monolith/apps/deals/models.py, finance/settlement.py -->

## How does the posting payment work?
- Every request is paid in full before it is published. There is no deposit and no deposit setting: no percentage, floor, ceiling, chosen amount or timing mode on the console.
- Creating a request starts it at `awaiting_deposit` (shown "Payment needed") with one posting payment order (`posting_deposit`, shown "Posting payment") for the whole fixed total (traveler reward + Wassla fee). The sender pays it and the request becomes `open` after provider confirmation and any required staff approval.
- The price is computed by the server for the parcel's route, weight, size and dates and frozen on the order. The sender cannot choose another amount. A later settings change, deadline change or Boost never changes it.
- The deal receives credit for all paid Boosts and the available posting payment after any earlier refunds. A shortfall can leave a balance due.
- If the sender cancels before acceptance, or the request is unmatched and refunded, the posting payment comes back in full, Wassla's fee included.
- A traveler can carry a paid parcel only if they can be paid in the currency the sender paid in (`payment_currency_not_accepted` otherwise).
- Guest payer: someone else can pay the posting payment (or an outstanding order) through a share link that only pays that amount (no access to the delivery). Link lifetime: 3 days (259,200 s, setting). Checkout attempt lifetime 1 hour (3,600 s, setting).
<!-- src: backend/monolith/apps/finance/services.py, finance/policy.py, finance/jobs.py, matching/posting_pricing.py -->

## How does the DZD (Chargily) amount work?
- EUR is always the real amount. Stripe charges in EUR. Chargily charges in Algerian dinars (DZD) using a server-calculated conversion; the app shows "Rate: EUR 1 = {rate} DA" and "You'll be charged". The app never calculates it.
- DZD = EUR cents x rate / 100, rounded UP to a whole dinar (no fractions). The rate is a setting with 6 decimals. Example at a rate of 150 DZD per EUR: 30.00 EUR = 4,500 DZD; 30.01 EUR = 4,501.5 -> 4,502 DZD.
- The rate comes only from Wassla settings (admin types it, with a source or reason); there is no automatic rate feed. The seeded 150 DZD is a placeholder an operator must set before real use. Enter 100 to 500 DZD per euro. Confirm any change over 10% in the console.
- A new rate applies only to Chargily attempts started afterwards. Each attempt keeps its own frozen rate and DZD amount; refunds use that frozen rate (full refund returns the exact dinars charged).
- Minimum Chargily charge 75 DZD; below that: "The converted amount is below the provider's minimum charge." (`amount_below_provider_minimum`).
- Default state: the shipped seed settings have Stripe, Chargily and new Chargily checkouts switched OFF until an admin enables them. The live values are on Business settings > "Provider availability" (admins can change them: "Accept new Stripe payments", "Allow Chargily", "Accept new Chargily checkouts").
- DZD payouts to travelers also use a rate frozen at payout creation (rounded up whole dinars). For a parcel paid with Chargily, the whole posting payment, every Boost payment and the DZD payout use that posting attempt's frozen rate.
<!-- src: backend/monolith/apps/finance/money.py, finance/services.py, finance/policy.py, core/migrations/0008_seed_prelaunch_provider_settings.py, finance/payout_snapshots.py -->

## What does each person see, and where?
- Each side sees only its own amount. Nobody but staff sees Wassla's fee.
- Sender, posting: one total, "You pay"; the posting payment screen shows the whole amount to pay before publishing.
- Sender, proposing to a traveler: no amount; the price is already paid and there is nothing to choose.
- Traveler, on an offer: "You receive" / "Total you receive"; includes any Boost bonus ("Includes a Boost bonus of {amount}. The total is locked in when you accept.").
- Deal money, sender: "You pay", "Remaining to pay" (for example after a partial refund), and after a cancellation or decision "Total paid", "Not refunded", "Refund to you". Traveler: what they receive, or "You receive {amount} for coming." after a late cancellation.
- Staff: the console deal and export pages show traveler total, platform total, and sender total with boost; the posting order shows as "Posting payment".
<!-- src: backend/monolith/apps/deals/serializers.py, l10n/app_en.arb, admin_panel/exports.py -->

## Which price settings can an admin change, and where?
All in the admin console, Business settings page. Each save creates a new audited settings version (needs a reason), affecting prices posted from then on only.
| Setting | Default | Where |
|---|---|---|
| Wassla commission | 25% | "Commission and the fixed price" |
| Minimum Traveler reward (global floor) | 7.00 EUR | same |
| Weight rate per kg | 2.50 EUR | same |
| Volumetric divisor | 6,000 cm³ per kg (form allows 1,000 to 10,000) | same |
| Fixed price multiplier | 120% (form allows 100 to 500) | same |
| Boost commission | 25% | "Boost commission" card (field "Wassla commission on boosts (%)", 0 to 100) |
| Chargily exchange rate | 150 DZD per EUR (placeholder) | "Chargily exchange rate" card (field "DZD for €1", plus "Rate source or reason") |
| Provider switches (Stripe, Chargily, new Chargily checkouts) | off in pre-launch seed | "Provider availability" |
| Hours to answer a proposal / reminder before | 6 h / 1 h | "Discovery, routes and proposals" (eyebrow "Marketplace features") |
| Allow sea legs | off | same |
Stored in the settings but with no console form (some are shown read-only in the "Every guardrail in operator units" table): distance bands, urgency amounts, weight step (0.5 kg), rounding step (0.50 EUR), detour rate (0.25 EUR/km), smallest boost (1.00 EUR), largest boost (1,000,000.00 EUR), boost ranking step (5.00 EUR) and cap (30), boost points (25 per weight, 200 max), Chargily minimum (75 DZD). The only way to change these is a new settings version posted in full through the staff settings API (needs `manage_settings`, a written reason, and is audited). The Django admin page for settings versions is read-only.
- Distance bands cannot be made finer than the published privacy distance bands (activation is refused: `pricing_bands_reduce_location_privacy`).
- Fixed in code (not settings): the fixed price formula, ceiling rounding of fees, EUR as the canonical currency, the posting payment credit rule, boost goes whole to the traveler, "sender proposes first", no negotiation, the 7-day choice after a missed deadline.
- If the active settings cannot be read, pricing fails closed (503), never guessing.
<!-- src: backend/monolith/apps/admin_panel/console_forms.py, admin_panel/console_views.py, core/admin.py, templates/admin/console/settings.html, core/policy_display.py, matching/policy.py, matching/posting_pricing.py -->

## Related price rules in other areas (summary)
- Late sender cancellation (inside 24 h of pickup): traveler compensation = 25% of the base reward (rounded up), at most 15.00 EUR; Wassla keeps its base service fee; the rest is refunded.
- Payout protection 48 hours after delivery; a dispute freezes payout. The traveler's payout equals reward + boost.
- Nobody accepts by the deadline: the sender has 7 days to extend the deadline or cancel for a full refund (Wassla's fee included); with no choice the request expires and is refunded in full automatically. See deliveries.md and money.md.
<!-- src: backend/monolith/apps/deals/cancellation.py, core/migrations/0006_seed_phase4_business_settings.py, finance/jobs.py -->

## Not covered here
- The current live (production) values of every setting; only seeded defaults were confirmed.
- Exact refund and dispute split amounts (see cancellations and disputes files).
- How VAT, Stripe or Chargily provider fees, or customs are handled: not found in the pricing code.
- Whether any declared-value cap affects price: declared value is required and must be marked accurate, but no price effect was found.
