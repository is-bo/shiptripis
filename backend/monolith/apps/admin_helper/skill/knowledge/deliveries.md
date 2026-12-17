# The life of a delivery

Covers: how a parcel request is created, proposed, accepted, paid, picked up, handed over, completed or cancelled, with every status, time window, code rule and who sees what.
Related files: pricing.md, money.md, problems-and-disputes.md, trips-and-matching.md, messages-and-notices.md, admin-console.md, settings-and-helper.md

Words used here: the sender posts a parcel request. The traveler carries it on a journey. A "deal" is created when a proposal is accepted. The recipient is the person who receives the parcel; they need no account.

## What are the steps of a delivery, start to finish?
1. Sender posts a parcel request. The server fixes the price; the request stays `awaiting_deposit` (shown "Payment needed") until the sender pays the whole amount, then becomes `open`.
2. Sender asks a traveler to carry the parcel at that fixed price (the sender always proposes first). The traveler accepts or declines; there is no counter-offer, and a decline closes that parcel for that trip.
3. When the traveler accepts, a deal is created and the posting payment is credited to it. Without a Boost the deal is funded at once. A Boost added after publishing is paid with its commission at acceptance, and the deal waits `payment_required` for that balance during the payment grace period.
4. The deal is `funded`. Exact addresses are revealed to the traveler. Sender gets a pickup code.
5. Sender records the recipient (name and email). Deal becomes `pickup_ready`.
6. At pickup the traveler types the sender's pickup code. Deal becomes `in_transit`. A 30-minute safety wait starts.
7. After 30 minutes the delivery code is released: the recipient is emailed it, the sender can see it. Deal becomes `delivery_ready`.
8. At handover the recipient tells the traveler the code and the traveler types it. Deal becomes `delivery_confirmed`, then `protection_window` (48 hours).
9. If nobody disputes, the protection window ends and the deal becomes `completed`; the traveler's payout becomes eligible (see money.md).
<!-- src: backend/monolith/apps/deals/lifecycle.py, handover/services.py, matching/v1_services.py, finance/services.py -->

## How does a sender create a parcel request? What is required?
Every request needs all of these (the server refuses otherwise):
- Pickup place and delivery place: an active locality or airport from the catalogue. They must differ. A place that cannot be matched is refused: "This place is temporarily unavailable for matching."
- Ready window start and end (start before end), and a deadline (at or after the window end, and in the future). Errors: "Ready window end must be after its start.", "Deadline must be at or after the ready window end.", "Deadline must be in the future."
- Weight: 0.01 to 100 kg, except for documents (see below).
- Declared value: 0 to 100,000,000 EUR cents.
- Fixed price: the server computes the traveler's reward for the parcel's route, weight, size and dates and adds Wassla's fee. The sender sends no reward and cannot choose the price; a reward field in the create call is refused as an unknown field.
- Title (max 160 characters), category (documents, box (`small_box`), electronics, clothing, other). The title is the app's "What's inside?" line.
- Documents (category `documents`) need no weight, no size and no description. The server refuses a weight (`documents_have_no_weight`) or any size (`documents_have_no_dimensions`) sent with documents, and stores the 0.5 kg pricing step itself as the weight. That stored 0.5 kg prices the request and counts against the traveler's space; the apps show "Documents" instead of a weight.
- A box (`small_box`) or electronics must state its size: without length, width and height the create call is refused with `dimensions_required` ("A box or electronics needs its size: length, width and height."). Clothing and other may leave the size empty. The description is optional for every category (owner decision, 2026-12-02).
- One photo of the item (required). It is uploaded first, then used by the create call. JPEG, PNG or WebP only, max 10 MiB. The server never keeps the uploaded file: it stores a new JPEG made from the pixels, upright, at most 2560 px on the longer side, with no hidden data (no location, camera or date). An animated image is refused.
- Five declarations, all must be ticked: description accurate, item legal, no prohibited goods, declared value accurate, customs responsibilities understood. Refusal: "This safety declaration must be confirmed."
Size and other options:
- Length, width, height: 0.01 to 500 cm each, all three or none. Required for a box and electronics, optional for clothing and other. Partial set refusal: "Enter length, width and height together, or leave all three empty."
- Description (max 2000, optional), handling notes (max 2000), fragile flag.
- Preferred pickup/drop-off point (a saved location of the sender, inside the chosen place).
- Boost: added only after publishing, never in the create call (see pricing.md).
- Target traveler: makes the request private to one traveler (a sender cannot target themselves). A targeted request stays private to its sender and target. Parcel details and photos share one rule. The sender and travelers with a negotiation or deal keep access, including after closure. Other members need a visible listing or a request addressed to them. A block in either direction or a staff hide prevents that access ("This request is not available.").
- Posting payment: the whole fixed price is paid before the request is published. There is no deposit amount for the sender to choose.
Not allowed: extra unknown fields ("This field is not accepted by the V1 delivery contract.").
<!-- src: backend/monolith/apps/parcels/serializers.py, parcels/views.py, matching/posting_pricing.py -->

## Which items are prohibited?
- The server has no list of prohibited items and does not check contents. The control is the sender's five declarations ("no prohibited goods", "item is legal", "customs responsibilities understood" and the others above). Item categories are only the five above.
- In the app, the posting form has a "See what can't be sent" link. It opens a sheet that only repeats "It contains no prohibited goods"; it shows no list.
- The public website has a draft "Prohibited items & acceptable use" page (marked "Review required before launch"). Never send: weapons, explosives, ammunition or items meant to harm people; illegal drugs, controlled substances or counterfeit goods; live animals, human remains, biological or hazardous materials; stolen goods, cash equivalents, or items meant to evade customs or sanctions; anything banned by the law of the departure, transit or arrival country, or by the airline, carrier or airport.
<!-- src: backend/monolith/apps/parcels/serializers.py, mobile/lib/features/requests/request_create_screen.dart, l10n/app_en.arb, web/prohibited-items.html -->

## How is the price set when posting?
The server fixes one price and the sender cannot change it. The traveler's reward is the formula's suggested price for the parcel's route, weight, size and dates: Wassla's minimum (chargeable weight and straight-line distance between the pickup and delivery places) times the console's fixed price multiplier, plus the short-deadline urgency amount, rounded up to €0.50. Wassla's fee is added on top at the commission rate. The sender sees the price, fee and total before posting (`POST /api/parcels/pricing-quote`); the app does no arithmetic. There is no sender-chosen reward and no minimum band. The price is frozen on the posting payment and never recomputed. Details and worked examples: pricing.md.
<!-- src: backend/monolith/apps/matching/posting_pricing.py, parcels/views.py, parcels/urls.py (parcels/pricing-quote) -->

## What are the parcel request statuses?
| Status | Meaning |
|---|---|
| `awaiting_deposit` | Created and waiting for the full posting payment (shown "Payment needed"). Not visible to travelers, cannot be proposed on. |
| `open` | Published. Travelers can see it and the sender can propose. |
| `matched` | An offer was accepted; the deal is funded at acceptance or waits for a Boost payment, and is not yet picked up. |
| `in_transit` | Parcel picked up. |
| `delivered` | Delivery confirmed (protection window). |
| `completed` | Deal completed. |
| `cancelled` | Cancelled by the sender, or the deal was cancelled/refunded after funding. |
| `expired` | Nobody took it by the deadline and the sender chose nothing within 7 days; refunded in full (see below). |
The status shown is worked out from the latest deal: no deal = the request's own status; deal `payment_required`, `funded`, `pickup_ready`, `payment_failed` or `disputed` before pickup = `matched`; `picked_up`, `in_transit`, `delivery_ready` (or pickup confirmed) = `in_transit`; `delivery_confirmed`, `protection_window` (or delivery confirmed) = `delivered`; `completed` = `completed`; `cancelled`, `expired`, `refunded`, `partially_refunded` = `cancelled`. Exception: a deal that was cancelled or expired BEFORE funding (and before pickup) sends the request back to `open`. A request already stored as `cancelled` or `expired` stays so.
<!-- src: backend/monolith/apps/parcels/lifecycle.py, parcels/models.py -->

## How does the posting payment work?
Every request is paid in full before it is published. There is no deposit and no deposit setting: no percentage, floor, ceiling, chosen amount or payment timing mode on the console.
- Creating a request always starts it at `awaiting_deposit` (shown "Payment needed") with one posting payment order for the whole fixed total (traveler reward + Wassla fee). The purpose and status keep the names `posting_deposit` and `awaiting_deposit`, shown in the console as "Posting payment" and "Payment needed".
- Paying it publishes the request (`open`). The provider's confirmation does that on the server; the app never decides it itself. The sender cannot choose another amount.
- At acceptance the posting payment is credited to the deal balance. Without a Boost the deal is funded at once. A Boost is added only after publishing and is paid with its commission at acceptance on the same rail and frozen rate as the posting payment.
- A traveler can carry the parcel only if they can be paid in the currency the sender paid in (`payment_currency_not_accepted` otherwise).
- If the sender cancels before acceptance, or nobody accepts by the deadline and the sender cancels (or chooses nothing for 7 days), the posting payment is refunded in full, Wassla's fee included. A card refund is automatic; a Chargily refund waits in the staff refund queue. See money.md and pricing.md.
<!-- src: backend/monolith/apps/finance/services.py ensure_posting_deposit_order/_publish_request_after_deposit, finance/jobs.py, finance/models.py -->

## When does a request expire?
A request is listed to travelers only while its deadline is in the future, it is `open`, has no active deal and is not targeted at one traveler. A request whose ready window has passed stays listed until the deadline, because its sender can still change the dates (see "Can the sender change a parcel request?").
- At the deadline of an open request with no deal, the "Deadline check and refund" background job (`deposit_expiry_refund`) tells the sender once per deadline: "No traveler by your deadline. Extend it, or get a full refund." (`parcel_deadline_passed`, with `auto_refund_at`). The request stays the sender's to decide for 7 days (`EXPIRED_REQUEST_CHOICE_WINDOW`, fixed in code). Travelers cannot match it in the meantime because its deadline has passed.
- Extend: the sender sets a new deadline (and pickup window if needed) through the usual parcel update. The request is open again at the same paid price; pending proposals made on the old dates are withdrawn and the deadline check moves to the new deadline.
- Full refund: the sender cancels; the posting payment is refunded in full, fee included (the usual cancel path: card refunds automatic, dinar refunds in the staff queue).
- With no choice after 7 days, the job marks the request `expired`, refunds the posting payment in full automatically (refund reason `deposit_expiry`, shown "Request expired unmatched") and ends its unpaid Boost.
- A request that found a traveler is not expired; its posting payment is credited, not refunded. The deal carries the posting price exactly, so nothing is left over today.
<!-- src: backend/monolith/apps/discovery/listings.py, finance/services.py _publish_request_after_deposit, finance/jobs.py handle_deposit_expiry_refund, parcels/services.py update_delivery_request -->

## Can the sender cancel a parcel request?
- Only the sender, only while `open` or `awaiting_deposit`, and only if the request has no live deal (an unpaid deal that expired or was cancelled does not block it: its posting payment credit was handed back, so the posting payment is refunded in full).
- Pending proposals on it are withdrawn and the negotiations cancelled. The posting payment (if paid) is refunded in full, Wassla's fee included, and the order cancelled. Any unpaid Boost ends. On an open request this is also the full refund the sender chooses when the deadline has passed.
- Errors: "Only the sender can cancel." (403); "A request with a Deal must use the Deal cancellation workflow." (409); "Cannot cancel a parcel in status '<status>'." (409).
<!-- src: backend/monolith/apps/parcels/services.py -->

## Can the sender change a parcel request?
- Only the ready window start and end and the deadline. The pickup city, delivery city, weight and size cannot be changed: the fixed price depends on the route, weight and size, so for those the sender cancels and posts a new request. Only the sender, with a confirmed email, while the request is `open` and has no live deal (an unpaid deal that expired or was cancelled does not block it). The app offers date changes from a partial match on Find Travelers ("Change my parcel's dates"), with the exact values that make that trip fit; the sender confirms on a sheet that shows before and after.
- Fields not sent keep their value. The result must pass the posting rules: window start before its end, end not after the deadline, deadline in the future.
- What happens: the sender's pending proposals on the request are withdrawn and their negotiations cancelled (reason `parcel_updated`, both people are told). A new deadline also moves the end of the Boost ranking and the deadline check; a past deadline can be extended this way and reopens the request at the same paid price. The price, Boost amount, tracking number and codes do not change.
- Route alerts and trip-fit alerts are not sent again after a change.
- Errors: `parcel_update_forbidden` "Only the sender can update this request." (403); `parcel_has_deal` (409); `parcel_not_updatable` "Cannot update a parcel in status '<status>'." (409, with the status); `pickup_place_id` or `delivery_place_id` refused (400); field errors as when posting.
<!-- src: backend/monolith/apps/parcels/services.py, parcels/views.py, parcels/serializers.py -->

## What is "I can carry this"?
A traveler tells a sender that one of the traveler's journeys could carry that request. The server checks the journey with the same engine as Find Travelers: a direct fit, or a same-route date difference the sender could reach by changing the dates (the answer lists those `differences`, and the app tells the traveler the sender will need to change their parcel first). A request aimed at this traveler can be answered too. It creates no offer, no price, no reservation; the sender gets one notification ("A traveler is interested in carrying your parcel") and still proposes first.
- Limit: 10 signals per traveler per rolling 24 hours (setting: Marketplace features, "I can carry this signals per traveler per day", 1 to 100).
- Repeating a signal for the same request and journey returns the existing one.
- Refusals: "This request is no longer open." (404), "Choose one of your own journeys." (404), "This journey cannot carry this request." (409), "You have reached today's limit. Try again tomorrow." (429), "Browsing requests is not available right now." (listings switched off).
- Also, when a request opens, fitting travelers (max 30, each at most 5 such alerts per day, settings in Marketplace features) are told once. That is not an offer either.
<!-- src: backend/monolith/apps/discovery/interest.py, core/marketplace_policy.py, discovery/alerts.py -->

## How does a proposal work? Who proposes first?
- The sender proposes first, to a specific traveler's journey, at the request's fixed price; the proposal carries no reward. The traveler cannot start a negotiation or name a price.
- The traveler accepts or declines. There are no counter-offers and no raises. A decline closes that parcel for that trip (`traveler_declined`): the sender cannot propose the same parcel to the same trip again. Another trip or another parcel starts fresh.
- While payout profiles are on, a traveler who has not chosen a payout currency cannot accept (`payout_preference_required`). Only the currency is needed (Profile > Payout methods); bank details can come later. The sender's proposals are never refused for it.
- A traveler whose payout methods are all in another currency than the sender paid cannot be proposed to or accept (`payment_currency_not_accepted`). They must choose a payout currency matching what the sender paid in.
- Only one pending offer per negotiation. A negotiation ("match") is `pending` until an offer is accepted, declined, withdrawn or expires. The proposer can withdraw while it is pending.
- While an offer waits, the sender cannot send a second one to the same trip for the same parcel (`offer_already_pending`, with the match id).
- A withdrawn or expired offer leaves no restriction.
- Checks at proposing: request is `open` (with its posting payment paid); journey is active or in progress and not paused; the traveler is not the sender; a targeted request only accepts its target traveler; the traveler can be paid in the currency the sender paid in; the journey must truly be compatible (route, timing, capacity); a partial match from Find Travelers cannot be proposed to until the sender changes the dates to fit it (the route cannot be changed). Boost cannot bypass compatibility.
- Offer statuses: `pending`, `accepted`, `declined`, `withdrawn`, `expired`. Old offers from before the fixed price may still show `countered` or `superseded`.
- Common refusals: "Only the request sender may propose first.", "A sender cannot propose to their own journey.", "The delivery request is not open.", "The journey is not active.", "This private delivery request targets a different traveler.", "The proposer cannot accept their own offer.", "The offer is no longer pending.", `traveler_declined`, `payment_currency_not_accepted`.
<!-- src: backend/monolith/apps/matching/v1_services.py, matching/views.py, matching/models.py -->

## What is the proposal deadline?
- Each proposal has a response deadline: the time it was sent plus 6 hours, or the pickup time of that match if that is sooner.
- One reminder goes to the person who must answer, 1 hour before the deadline (not sent if that moment is not after the offer was sent).
- From the deadline on, the offer cannot be accepted, declined or withdrawn: refusal `offer_expired` ("The response deadline of this offer has passed."), even before the background job runs. The job then sets it `expired` and ends the negotiation; the request stays open so the sender can propose to someone else. Expiry reserves nothing, charges nothing and creates no reliability mark.
- Settings (console Settings, "Discovery, routes and proposals", eyebrow "Marketplace features"): "Give proposals a response deadline" (on by default), "Hours to answer a proposal" (default 6, 1 to 168), "Remind the person who must answer, hours before the deadline" (default 1; 0 = none; must be smaller than the hours). Applies to proposals sent from then on; an existing offer keeps its deadline. With the switch off new proposals have no deadline.
<!-- src: backend/monolith/apps/matching/offer_deadlines.py, core/marketplace_policy.py, admin_panel/console_forms.py -->

## What happens when an offer is accepted?
- Only the other party may accept. The server rechecks compatibility, capacity (weight, volume, parcel count on every leg), that the request is still open, and that the traveler can be paid in the currency the sender paid in (`payment_currency_not_accepted`).
- If a Boost is included, the acceptor must confirm the total; if it changed they get `offer_economics_changed` and must review again.
- A deal is created with the frozen terms: the fixed reward and fee from the posting payment, plus any Boost. The balance order is credited with the posting payment. Without a Boost the balance is fully covered and the deal moves to `funded` at once. With a Boost, only the Boost and its commission remain to pay and the deal waits `payment_required`; space on the traveler's legs is reserved for the payment grace period (seeded 3600 seconds = 1 hour, stored setting `reservation.payment_grace_seconds`, shown read-only in Settings; no console form).
- Offer becomes `accepted`, negotiation `accepted`, request `matched`. Competing pending offers on the same request are expired.
- Accepting the same offer again returns the existing deal.
- Other refusals: `request_already_matched`, `journey_not_active`, `capacity_exceeded`, `incompatible_candidate`, `payout_preference_required` (the traveler has no payout currency yet), `payment_currency_not_accepted` and `payout_profiles_disabled`. Nothing is created or moved on a refusal; the sender can choose another traveler or cancel for a full posting payment refund.
<!-- src: backend/monolith/apps/matching/v1_services.py, finance/payout_snapshots.py, finance/services.py -->

## What are all the deal statuses and what do they mean?
| Status | Meaning |
|---|---|
| `offer_accepted` | Exists in the list but new deals start at `payment_required`. |
| `payment_required` | Waiting for the sender's payment; space reserved. With the fixed price, only a Boost and its commission can be owed here (or the difference after a staff refund of part of the posting payment). |
| `funded` | Paid in full. At acceptance when there is no Boost; after the Boost balance otherwise. Waiting for the sender to record the recipient. |
| `pickup_ready` | Recipient recorded; traveler may confirm pickup. |
| `picked_up` | Pickup code accepted (passes straight on to `in_transit`). |
| `in_transit` | Traveler carries the parcel; delivery code still locked. |
| `delivery_ready` | The 30-minute buffer passed; delivery code released. |
| `delivery_confirmed` | Delivery code accepted (passes straight to `protection_window`). |
| `protection_window` | 48 hours after delivery. Payout cannot be released; a dispute is possible. |
| `completed` | Protection ended cleanly, or a dispute was decided for the traveler. |
| `cancelled` | Cancelled before funding, or after funding with nothing collected. |
| `expired` | Not paid within the grace period; reservation released. |
| `payment_failed` | In the list but never set by any code: after a failed payment the deal stays `payment_required` and the sender retries. |
| `disputed` | A dispute is open; payout frozen. |
| `refunded` | Sender fully refunded (cancellation, no-show or dispute). |
| `partially_refunded` | Sender refunded part; traveler got compensation or a share. |
Only one active deal can exist per request at a time. For lists the server groups deals: active (anything still moving), completed (delivery confirmed, protection, completed), cancelled (cancelled, expired, refunded, partially refunded).
<!-- src: backend/monolith/apps/deals/models.py, deals/activity.py, deals/lifecycle.py -->

## What happens if the sender does not pay in time?
The reservation lasts the payment grace period (seed 1 hour). It applies to a balance left after acceptance (a Boost and its commission). A background job and a sweep then release it: deal `expired`, negotiation `expired`, space freed, the balance order closed, request back to `open` (its posting payment credit is handed back and its unpaid Boost comes back with it). A payment that arrives after this is recorded and refunded; it does not revive the deal.
Before paying, either party can cancel: the deal becomes `cancelled`, space freed, request back to `open`, free of charge.
<!-- src: backend/monolith/apps/deals/services.py, finance/jobs.py -->

## What changes at funding?
- Deal `funded`; the funded time is stored. Prices stay as frozen at acceptance.
- The lifecycle rules are copied onto the deal (30-minute buffer, 48-hour protection, review window, cancellation rules, code limits). A later settings change does not affect this deal.
- Agreed pickup time is frozen (from the match's pickup time, else the request's ready-window start, else the leg departure). The match's pickup time is the last moment the parcel can be handed over: the end of the overlap of the sender's ready window and the traveler's time at the pickup stop (after arriving there, inside the stop's handover window if set, before leaving), so it can be earlier than the departure. When the sender accepts a new schedule and it takes effect, pickup shifts with the departure. The cancellation cutoff and no-show window use the revised pickup. The original agreement stays on file.
- The funded arrival time is frozen (used as a payout floor: payout is never released before it).
- Any Boost paid is consumed (cleared from the request).
- The sender's pickup code is created.
- Exact locations become visible to the traveler. Before funding, a traveler (and everyone but the sender) sees only the coarse public location (public label, city, region, rough coordinates). After funding the traveler of the funded deal sees the sender's exact pickup and delivery locations. The funded route (legs and times for this parcel) is shown to both parties only after funding.
<!-- src: backend/monolith/apps/deals/services.py, parcels/serializers.py, deals/route.py -->

## Who is the recipient and when is it set?
- Recipient: full name (max 120), email (required), phone (max 32, optional), delivery note (max 1000, optional), language.
- Only the sender can set or change it, only after funding and before pickup is confirmed. Errors: "Only the sender can set the delivery recipient.", "Recipient details are collected once the delivery is funded.", "The parcel has already been picked up; the recipient can no longer be changed here."
- Setting it moves `funded` to `pickup_ready`. Without it both the sender's pickup code reveal (and rotation) and the traveler's pickup code are refused (`recipient_required`).
- Who sees it: sender and staff see everything. The traveler sees only "recorded" before pickup, and after pickup the name and delivery note. The traveler never sees the email or phone. Nobody else sees anything. Changes are logged on the timeline without the new values.
<!-- src: backend/monolith/apps/deals/recipient.py, deals/serializers.py -->

## How does pickup work (the pickup code)?
- The sender gets an 8-character code when the deal is funded, but can reveal it in the app (and rotate it for a new one) only once the recipient is recorded, when the deal is `pickup_ready`, and before pickup. The traveler cannot view it; they must be given it in person by the sender and type it in.
- Code alphabet is letters and digits without I, L, O, U. Typing ignores case, spaces and dashes (I/L read as 1, O as 0).
- Pickup is accepted only when the deal is `pickup_ready`. On success: pickup time stored, deal `in_transit`, capacity marked in transit, sender emailed "Pickup confirmed", the 30-minute timer starts, and the delivery code is created in a locked state.
- After pickup the deal cannot be cancelled; use a dispute.
- Code errors: `recipient_required`, `deal_not_pickup_ready`, `pickup_already_confirmed`, `code_not_available`.
<!-- src: backend/monolith/apps/handover/services.py, handover/codes.py, core/phase4_policy.py -->

## How do wrong codes, lockouts and rotation work?
Defaults (stored per deal at funding; seed values):
- Code length 8.
- 5 wrong tries lock the code for 15 minutes (900 s). After 3 such lockouts the code is locked for good; only the sender rotating it gives a usable new one.
- At most 12 attempts per rolling hour per code kind; beyond that `handover_rate_limited` ("Too many attempts. Try again later.", HTTP 429).
- A wrong code always answers "That code is not valid for this delivery." plus attempts remaining and lock time. Messages never say how close the guess was.
- Only the traveler can submit codes ("Only the traveler can submit a handover code."); only the sender can view or rotate ("Only the sender can view a handover code.").
- Rotation replaces the old code. Pickup rotation: only in `pickup_ready`, before pickup (the recipient is recorded). Delivery rotation: only after the 30-minute buffer, while in carriage, before delivery; it re-sends the recipient's email with the new code.
- Every submission and every time the sender views a code is logged (never the code itself).
<!-- src: backend/monolith/apps/handover/services.py, core/phase4_policy.py -->

## Why can't the traveler see the delivery code? How is it sent?
The traveler has no way to view it at all (no screen, API or message returns it to them). The delivery code is created at pickup but locked for 30 minutes (1800 s; stored per deal). During the 30 minutes nobody can see it, including the sender; revealing or rotating is refused with `delivery_code_buffer_open` ("The delivery code is inside its safety window.").
When the 30 minutes pass (a scheduled job, or the sender opening the code, whichever is first):
- Deal becomes `delivery_ready`.
- The recipient is emailed the code (in the recipient's language, with tracking number, recipient name and sender name). The code is added only when the email is built, never stored in the message.
- The sender is emailed that the code is available and can view it in the app.
- The traveler only gets a refreshed deal; they learn the code only by the recipient reading it aloud.
If the email never reaches the recipient, the sender can read the code to them or rotate it.
<!-- src: backend/monolith/apps/handover/services.py, handover/codes.py, deals/recipient.py -->

## How is delivery confirmed?
The traveler types the delivery code the recipient gives them, while the deal is `delivery_ready`. On success: delivery time stored, deal `delivery_confirmed` then `protection_window`, protection ends 48 hours later (172,800 s, from payout setting "protection window", stored per deal), the review window opens (14 days, 1,209,600 s), both parties are emailed "Delivery confirmed", a reminder email goes 24 hours before protection ends (server setting PROTECTION_ENDING_REMINDER_SECONDS, default 86,400), and the rating invitation is sent. Refusals: `delivery_code_buffer_open`, `delivery_already_confirmed`, `pickup_not_confirmed`.
<!-- src: backend/monolith/apps/deals/lifecycle.py, handover/services.py -->

## How does a deal auto-complete?
When the protection window ends, a scheduled job evaluates the payout. The deal becomes `completed` automatically if: there is no active dispute and the time is past `max(protection end, funded arrival time)`. Then the payout becomes eligible and both parties are emailed "protection ended". If a dispute is active, the payout is frozen and the deal stays `disputed`. If the funded arrival time is later than the protection end (an unusually early delivery), the deal is still closed out as `completed` while the payout waits for that time. Payout details: money.md. A dispute resolved for the traveler can also complete a deal without a confirmed delivery; a dispute can also end as `refunded` or `partially_refunded`.
<!-- src: backend/monolith/apps/finance/payout_release.py, finance/jobs.py, deals/lifecycle.py -->

## Who can cancel a funded deal and what does it cost?
Allowed only for the sender or the traveler, only while `funded` or `pickup_ready`, and only before pickup. The server quotes first (`GET deals/<id>/cancellation`), then performs it (`POST deals/<id>/cancel`).
| Case | Result |
|---|---|
| Traveler cancels | Sender refunded in full. No compensation. Recorded as a reliability signal. |
| Sender cancels more than 24 hours before the agreed pickup | Sender refunded in full. |
| Sender cancels 24 hours or less before the agreed pickup (exactly 24 h counts as late) | Traveler is compensated 25% of the base traveler reward (rounded up), capped at EUR 15.00; Wassla keeps its base service fee; the rest goes back to the sender. |
| Sender cancels after declining the traveler's new times | Treated as a traveler cancellation: full refund, no compensation. |
Worked example: base reward EUR 20.00, sender cancels 5 hours before pickup: 25% = EUR 5.00 to the traveler, Wassla keeps its EUR 5.00 base fee (25% of the reward), the sender gets back the remaining EUR 15.00. If reward was EUR 200: 25% = EUR 50.00, capped to EUR 15.00. The Boost part and its commission are not part of either figure.
- Cutoff defaults (Deal-frozen): 86,400 s, 2500 bps, EUR 15.00 cap, 10000 bps of the base fee kept. If no agreed pickup time exists, it counts as early (no penalty).
- Result status: `refunded` (all back), `partially_refunded` (compensation paid), `cancelled` (nothing had been collected). The parcel request becomes `cancelled` (not reopened; the sender must post a new request and pay a new posting payment). Space is freed, codes cancelled, both emailed "deal cancelled".
- Refusals: `cancellation_not_available_after_pickup` ("This parcel has already been picked up. Open a dispute instead."), `use_pre_funding_cancellation` ("This delivery has not been funded yet; use the standard cancel action."), `deal_not_cancellable` ("This delivery can no longer be cancelled."), `not_authorized` ("Only a party to this delivery can cancel it.").
- Cancelling again after a cancellation returns the same answer, not an error.
<!-- src: backend/monolith/apps/deals/cancellation.py, deals/views.py, core/migrations/0006_seed_phase4_business_settings.py -->

## What if the traveler changes the journey times? Declined schedule change?
A traveler may re-time legs of an active journey. A parcel is "affected" if on that leg, and "material" if the new arrival is after its deadline or moves more than 360 minutes (6 hours; setting "route change material shift minutes", 30 to 10,080) from the last agreed arrival, or the pickup moves by the same amount (or earlier than agreed pickup), or the traveler would now reach the pickup stop after the agreed pickup time. A collected parcel is only informed. With no material parcel the change applies at once. Otherwise each material sender accepts or declines; it applies when all accept, collected or inactive; the traveler can withdraw it. A sender who declines may cancel, and that cancellation is treated as the traveler's (full refund, reason `declined_schedule_change`). Funded arrival, payout floor and agreed pickup stay as frozen.
<!-- src: backend/monolith/apps/trips/schedule_changes.py, core/marketplace_policy.py, deals/cancellation.py -->

## What are no-show reports and what does staff do?
- Reporting (parties): the person left waiting reports. A traveler reports `sender_unavailable` ("The sender did not come"); a sender reports `traveler_no_show` ("The traveler did not come"). Allowed only from the agreed pickup time until pickup is confirmed, on a funded, active deal with no no-show already recorded. Refusal `no_show_report_not_allowed` with reason: `deal_not_funded`, `deal_not_active`, `pickup_time_unknown`, `pickup_time_not_reached` (with when), `pickup_already_confirmed`, `no_show_already_recorded`. Wrong person: "Only the person who was left waiting can report this."
- Either party may report delivery problems. The traveler can refuse the parcel before pickup. Parcel incidents can be reported during carriage and while the dispute window remains open after delivery. Reports have no financial effect. See problems-and-disputes.md for parcel value claims, evidence and timing.
- Staff: Console, Disputes > Problems list shows the reports; a no-show report has a "Record a no-show" link to Marketplace > Deals > (deal) > no-show page. Needs the "record no-show" permission. Staff choose the party (sender or traveler) and add a note (max 255).
- Traveler no-show: sender refunded in full, deal `refunded` (or `cancelled` if nothing was collected), request cancelled, space freed, reason `traveler_no_show`. Sender no-show: by default the same money as a late sender cancellation (25% of the base reward to the traveler, Wassla keeps its base fee, the rest back to the sender), deal `partially_refunded` (`refunded` if nothing was kept, `cancelled` if nothing was collected), request cancelled, space freed, reason `sender_no_show`; staff may override with a full refund or record only. Not allowed after pickup, or if a no-show was already recorded (the second call returns the first).
<!-- src: backend/monolith/apps/problems/services.py, deals/cancellation.py, admin_panel/console_problems.py, admin_panel/console_urls.py -->

## What is the tracking number?
Format `WSL-` plus 8 characters from `23456789ABCDEFGHJKMNPQRSTVWXYZ` (no 0, 1, I, L, O, U), e.g. `WSL-7K3M9QXD`. Random, created with the request, never changes, never reused, identical across all deals of that request. It only identifies a parcel and authorises nothing. People may type it in lower case, without the hyphen or without `WSL`. Shown to: the sender on their request, both parties on the deal and in emails (pickup, delivery, cancellation, rating, protection and payout emails, recipient code email, and offer reminders); a traveler sees it through a deal or proposal they are part of, not on the open request. Console titles also use it (e.g. "Record a no-show · WSL-…").
<!-- src: backend/monolith/apps/parcels/tracking.py, parcels/serializers.py -->

## What progress updates and reminders does the traveler give?
- On each leg of a journey the traveler reports "departed" and "arrived" (and "at the port" on sea legs, which are off by default). Order is enforced (departed before arrived; each departure needs the previous leg's arrival; error `progress_out_of_order`). "Departed" opens 3 hours before the planned departure; "arrived" opens after the planned departure (`progress_too_early` otherwise). A report can be retracted within 10 minutes unless a later report exists.
- A report is copied to the timeline of every funded parcel on that leg, labelled "reported by the traveler", and tells the senders. It is a statement only: no status change, no money.
- Reminders to the traveler (stored setting `marketplace.reminders`, default on): ask "departed?" 30 minutes after planned departure and "arrived?" 60 minutes after planned arrival, only if the leg carries a funded parcel; repeat every 180 minutes, at most 2 repeats. These have no form on the console Settings page; they change only through a full new settings version posted through the staff settings API (needs `manage_settings`).
<!-- src: backend/monolith/apps/trips/progress.py, core/marketplace_policy.py -->

## What does each person see at each step?
| Step | Sender | Traveler | Recipient |
|---|---|---|---|
| Request open | Full request, tracking number | Public card only (no address, no recipient) | Nothing |
| Offer | Offer, deadline | Offer, deadline, coarse locations | Nothing |
| Payment required | Deal, cancel option, pay | Deal, reserved | Nothing |
| Funded | Pickup code, can set recipient | Exact locations, funded route | Nothing |
| Pickup ready | Pickup code | Can enter pickup code | Nothing |
| In transit (first 30 min) | Countdown, no delivery code | Name and note of recipient | Nothing |
| Delivery ready | Delivery code (view/rotate) | Can enter code, never see it | Emailed delivery code |
| Protection window | Countdown, can dispute | Countdown, payout state | Nothing |
| Completed | Rating invite | Payout status, rating invite | Nothing |
Staff see the full stored timeline.
Each party's timeline shows only allowed fields (status, times, amounts, ids), never code material or contact details.
<!-- src: backend/monolith/apps/deals/serializers.py, deals/timeline.py, deals/recipient.py -->

## Where does staff see deals and requests?
- Console menu: Marketplace > "Delivery requests" (view_requests), "Journeys" (view_journeys), "Deals" (view_deals; each deal has a detail page with its timeline and a no-show page); Disputes > "Disputes" and "Problems" (view_disputes).
- Settings > "Business settings": the "Discovery, routes and proposals" card (eyebrow "Marketplace features") holds the proposal deadline switches and the "I can carry this" cap. The page also has the pricing form ("Commission and the fixed price"), Chargily exchange rate, provider availability and boost commission forms.
- The handover buffer (30 min), protection window (48 h), payment grace (1 h), free-cancellation cutoff, late-cancellation compensation and cap, and review window are shown read-only in the "Lifecycle guardrails" table. No console form changes them; they change only through a full new settings version posted through the staff settings API (needs `manage_settings`, a written reason, audited). A change never affects a deal already funded.
<!-- src: backend/monolith/apps/admin_panel/console_urls.py, admin_panel/console_forms.py, core/templatetags/shiptrip_admin.py NAVIGATION, templates/admin/console/settings.html, admin_panel/views.py AdminSettingsView -->

## Not covered here
- Mobile screen-by-screen wording for the delivery screens (see app-walkthrough.md).
- Boost bands, payment flow, refunds, payouts, disputes and ratings in depth (see pricing.md, money.md, problems-and-disputes.md, reviews.md).
