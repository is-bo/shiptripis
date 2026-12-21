# Wassla mobile implementation plan

[French review PDF](Wassla-revue-mobile-FR.pdf) · [Design gallery](index.html) · [59-route audit](AUDIT.md) · [Priority designs](overview.png) · [Previous revisions](revisions.png) · [Journey and Messages](journey-messages.png)

**Style A · `codex/wassla-next` · App baseline `94e2fad9`.** The 66 review views, including four earlier form examples, illustrate 21 route layouts worth restructuring, 26 routes that benefit from focused edits and 12 to leave structurally alone. Several views cover different states of the same route. The proposals do not change production code.

## Style A across all 59 routes

![Home, Journey, My parcels and Profile in French](style-a.png)

The owner selected [the navy journey card](screens/active-fr-light.png). Apply the same visual language to every route, including those marked **Keep** in the audit. Keep the light canvas white. Use one strong navy area where it helps identify a trip, a person or a balance. For a form, search result or warning, let the task itself lead. A second banner costs space and competes with the primary action.

The [French PDF](Wassla-revue-mobile-FR.pdf) covers 108 views per theme across all routes. **Maquette** marks a proposed layout and **Présentation actualisée** marks the current structure rendered with Style A. Both use synthetic fixtures. The gallery retains 18 original app captures for comparison. The four earlier form examples still document the old sequence.

### 0 · Shared visual implementation

Finish this package before porting individual flows. Implement in the existing theme and components so access, recovery, loading, error and guest views inherit the same treatment. No new dependencies, asset downloads, routes or API changes are needed for styling.

| Role | Light theme | Dark theme |
|---|---|---|
| Canvas, cards and raised surfaces | White `#FFFFFF`, no paper grain | Canvas `#091620`, cards `#11212C`, raised `#172A37` |
| Card and ticket outline | 1 logical pixel `#CBD5DE` | 1 logical pixel `#355168` |
| Primary action | Navy `#042D49` with white text | Pale blue `#B6D0EB` with ink `#0E1F2C` |
| Ordinary secondary action | Blue `#2A62A6` on `#EAF2FB`, matching blue outline | Blue `#89B9EF` on `#10243B`, matching blue outline |
| Report a delay | Terracotta `#9B4318` on `#FCEBE0`, clock and label | Warm orange `#E8763A` on `#3A1E0E`, clock and label |
| Selected tab and navigation destination | Sun `#FBBC04` with ink text or icon | Same sun and ink |
| Quiet control track | Cool grey `#F0F2F5` | Blue grey `#182E3E` |
| Selected form choice | Navy fill, white check and label | Navy fill, white check and label with a visible blue edge |

1. **Theme and typography.** Extend [tokens.dart](../../mobile/lib/design/tokens.dart) and map the roles in [theme.dart](../../mobile/lib/design/theme.dart). Apply them to Scaffold, AppBar, navigation, cards, sheets, input decoration, dialogs, disabled and focus states. Use Fraunces for section headings, DM Sans for Latin labels, Noto Sans Arabic for Arabic and the existing timer and money styles for data. Keep status fills independent of category and button colors. Avoid changing every inverse surface just to style primary buttons.
2. **White card boundaries.** In [AppCard](../../mobile/lib/design/components/primitives.dart) preserve the 20 px corner radius, 12–16 px padding and 12–16 px gaps. The light card uses two navy shadows, 6% opacity at 3 px down with 9 px blur and 3% at 1 px down with 2 px blur. Keep the dark elevation set. In [BoardingCard](../../mobile/lib/design/identity.dart) stroke the existing outer path, including both cutouts. Match the clip, fill, shadow and hit area. Align the perforation with the cutouts when content wraps. Decorative edges cannot be the only indication of an action.
3. **Header composition.** On the flight card, blend navy `#042D49` into `#1D5086` diagonally, paint a clipped globe grid at 12% white and put the yellow plane on a dotted arc. Use the same dark gradient in both themes. Keep paint out of semantics and behind live text. Place flight number, date and status above the endpoints. Reserve the light or dark card footer for the actual next step. Keep the plane and arc decorative. A drive uses the existing vehicle and road cue. Respect the transport switches. Show real cities, times, dates and airport codes, with flags from the country picker. With large text or long names, shorten the arc first and then stack the endpoints. In Arabic reverse the path and direction while preserving time and flight number order.
4. **Controls.** Use [AppButton](../../mobile/lib/design/components/primitives.dart) for full-width confirmations. Outline blue secondary actions at approximately 80% of their foreground color over the tinted fill. Reserve the clock and terracotta treatment for delay reporting. Keep destructive actions in the danger role with existing confirmation. In [forms](../../mobile/lib/design/components/forms.dart) and [navigation](../../mobile/lib/design/components/navigation.dart) apply sun to the selected tab, dark ink to its label and the existing accessibility selected state. A checked date, weight or duration uses the navy choice style. In a step indicator, mark prior steps in green, current in yellow and upcoming in neutral, with a text step count. Preserve focus, progress, disabled semantics, loading and double-tap protection.
5. **Icons and messages.** Pair document blue, clothing terracotta, general parcel green and electronics violet with the existing item icon and label. Resolve categories from catalogue or summary data. Use the same mapping in search, tickets, creation and handover. Keep sending and carrying labels and their distinct icons. Give incoming messages a tinted background with a visible outline on white. Outgoing bubbles use navy and white. Preserve timestamps, unread indicators and required warnings.
6. **Regression gate.** Render standard and long fixtures at 320, 360 and 390 logical pixels, with default and enlarged text, light and dark themes and English, French and Arabic. Verify the ticket edge at both cutouts with real shadow blur enabled. Verify 4.5:1 contrast for normal text, 3:1 for large text and essential graphical cues, including focus and selection. Test with color removed, screen readers and reduced motion. Keep tap targets at least 48 × 48 and scroll above the keyboard and system insets. Add widget coverage for default, pressed, disabled, selected, loading and error variants, then run the full gate below.

### Where to apply each treatment

| Area | What carries the visual emphasis | Review example |
|---|---|---|
| Entry, account access and recovery | Existing mark, chapter artwork, navy submit and blue recovery actions. Keep code and password fields prominent. | [Sign up](screens/signup-fr-light.png), PDF pp. 2–7 |
| Home, discovery and matching | Yellow sender tile and navy travel tile. White comparable results with flags, colored item tiles, prices and outlined actions. | [Home](screens/home-fr-light.png), [Find parcels](screens/browse-fr-light.png) |
| Create, edit, proof and scheduling | Plain form cards, progress and selected choices. Use the navy route summary for flight review and ticket proof. Keep before and after times legible side by side. | [Review](screens/trip-review-fr-light.png), [Schedule](schedule.png) |
| My trips, Journey and handover | Navy itinerary on the live trip, framed pickups, blue chat shortcut and an independent delay action. For a draft, keep the draft indicator and omit live status. | [Active](screens/active-fr-light.png), [Details](screens/trip-info-fr-dark.png) |
| My parcels, tracking and chat | Outlined tickets, progress steps and one distinct action. Keep both chat directions visible against white. | [Parcels](screens/parcels-fr-light.png), [Chat](screens/chat-fr-light.png) |
| Boost, payment, dispute and cancellation | Use clear money lines, navy payment, blue alternatives and the appropriate warning or destructive control. Preserve provider branding and exact quotes. | [Boost](boost.png), [Dispute](screens/problem-fr-light.png) |
| Profiles, messages and preferences | Identity header with only permitted fields. Leave visibility, switches and settings on separate surfaces. Tint selected rows and preserve check marks. | [Public profile](screens/public-fr-light.png), [Alerts](screens/push-fr-light.png) |
| Earnings and payout setup | Emphasize the paid amount in navy. Keep other buckets, held funds, payment methods and evidence on white cards with clear labels. | [Earnings](screens/earnings-fr-light.png), PDF pp. 52–55 |

**Ready for screen implementation** when the shared components reproduce [these four examples](style-a.png) with the same fixture data, the 59-route audit has a checked light and dark example for each row, and changing appearance preserves the draft, selected tab, request state and pending operation. Record any approved exceptions in the relevant package.

## Shorter creation flows

[Send a parcel in three steps](send-parcel.png) · [Add a journey in four steps](add-journey.png)

These counts cover the path to review. They exclude pickers, optional editors, payment and the publication checklist. Completion times still need to be measured.

| Flow | Current | Proposed sequence | What changes |
|---|---|---|---|
| Send a parcel | 4 pages | Where and when → Parcel → Review | One fewer forward action. Returning senders can choose a recent route in one tap. |
| Add a journey | 6 pages | Route → Transport and times → Capacity → Review | Two fewer forward actions. A traveler can tap a weight, check existing preferences and leave meetup times for chat. |

The Send a parcel and Add a journey tabs in the [gallery](index.html) show the proposed sequence with alternative states below. Earlier forms keeps the four prior examples for comparison. Section 6 covers validation, shortcuts and recovery.

## What success looks like

Start with the four decisions people make repeatedly. Can I find the parcel I mean and tell who acts next? Can I see when I leave and which handovers need me? Can I compare two parcels without reading a paragraph? Can I find a setup problem or my payout settings without hunting?

| Screen | Proposed first viewport at 360 × 760, standard text | Protect when space is tight |
|---|---|---|
| [My parcels](screens/parcels-en-light.png) | Active and History, three typical short cards including actions and docked navigation | Stage, complete action and route. Allow more scrolling for longer data. |
| [Journey](screens/journey-en-dark.png) | Empty trip with actions to find work. [With bookings](screens/active-en-light.png), show the shared route, local times, delay action, tabs and two typical pickups | Urgent blockers, actual stops, permissions and local-day changes outrank compactness. |
| [Find parcels](screens/browse-en-dark.png) | Three untouched filters and three typical cards with aligned earnings | Actual charge currency, full pickup range, deadline, fragile and category information. |
| [Profile](screens/profile-en-light.png) | Identity once, public profile, reviews and both money links, then preferences | Account issues can push money down. Never hide verification failures, rejected-photo notices or help. |

These are sample layout targets, not fixed card heights. The previews exclude OS status and gesture insets. A real device may fit less. Scroll before clipping or shrinking type.

## Changes to check in this revision

Profiles includes the private state and a visitor’s view. Journey & inbox includes the active trip and message cards. The table lists behavior to verify after implementation.

| Surface | Layout decision | Behavior to verify |
|---|---|---|
| [My parcels](screens/parcels-en-light.png), [Needs your attention](screens/home-en-light.png), [Find parcels](screens/browse-en-dark.png) and [Find travelers](screens/travelers-en-light.png) | Place the country picker’s 24 × 16 flags beside both city names. Keep parcel type icons separate. | Test the correct two countries, a domestic route, a missing code and RTL order. A long city wraps without displacing the price or hiding the action. |
| [Journey with bookings](screens/active-en-light.png) | Keep pickups on Deliveries. Move totals, full airport names and progress history to [Trip details](screens/trip-info-en-light.png). | Verify early, available and reported boarding on the correct leg. Delay remains available independently. Stack actions if labels need room. |
| [Public profile](screens/public-en-light.png) | Lead with visibility, show one compact public card, then editable routes and one privacy note. | Check what a visitor can see before and after opting out. Verify a failed save restores the actual value and shows recovery. |
| [Send a parcel](screens/parcel-dates-en-light.png) | Pair each city with its own timing shortcuts and editable results on the first page. | Compare every shortcut and manual edit with the original form using the same clock and zones. Check the submitted timestamps. |
| [Add a journey](screens/trip-space-en-light.png) | Put weight, preferences and optional meeting times on one page. | Compare the selected mode, airports, times, connections and stored draft across Back, Next and edit. |
| [Someone else can pay](screens/payment-en-light.png) | Give this option the width of the checkout area with a short explanation beneath its title. | Verify eligible, existing-link, unavailable, expired, revoked and payment-pending states with the same account permissions. |
| [Messages](screens/messages-en-light.png) | Use one card per conversation with a gap between cards. Show name and preview above the role, parcel and route. Keep gold Sending and blue Carrying icons with their labels. | Check both roles with the same contact, in both themes and with color removed. Each row still identifies the parcel. |

**Country icons.** Share the flag presentation in [CountryChoiceTile](../../mobile/lib/design/components/place.dart). Use its `ClipRRect`, `AppRadius.rXs` and `CountryFlag.fromCountryCode` with the same dimensions. Use canonical country codes available on the place, request, candidate stop or delivery. Never use flag emoji or infer a country from the city name. If the code is absent or unsupported, show the city alone without an empty slot. Keep endpoint names in the accessible route label. For threads with city names alone, use existing associated route data only if already available. Do not fetch a separate record per row.

## Design contract for every package

1. **Read the live branch.** Use [CLAUDE.md](../../CLAUDE.md), [fixed-price rules in section 30](../WASSLA_DISCOVERY_PRO_SPEC.md#30-fixed-price-paid-in-full-before-posting-ismail-2026-12-16), [router](../../mobile/lib/app/router.dart), [shell](../../mobile/lib/features/shell/app_shell.dart) and current widgets. Earlier PRODUCT.md, DESIGN.md and handoff examples predate changes to navigation, colors and payments. Keep the four real tabs and header actions. Use the existing routes, dependencies and pricing policy. Section 6A identifies the extra input needed if the server must independently enforce a packaging declaration.
2. **Use the installed system.** Build on [tokens](../../mobile/lib/design/tokens.dart), [typography](../../mobile/lib/design/typography.dart) and [theme](../../mobile/lib/design/theme.dart). Use AppSpace.gutter (16), md (12) on compact cards, sm (8) between related facts and lg or xxl between subjects. Use headlineSmall for screen titles, titleLarge for real sections, titleMedium for primary data, bodyMedium for supporting text and bodySmall for short metadata. Keep existing type scaling and digit styles. Use AppCard, BoardingCard, DashedDivider, AppSegmentedChoice, StatusPill, AppButton, AppTopBar and AppScaffold. Apply Style A at the shared component level first.
3. **Use the existing roles.** White and navy anchor light mode. Use brandInk for dark-mode text, accent for the existing selected tab and marquee action, success for confirmed steps, info for current progress, waiting for a pending state, attention for an action, danger for a problem. Pair color with words and shape. The compact controls in pictures are visual bounds. Give every control at least AppSpace.minTapTarget (48 logical pixels), including icons and adjacent card actions.
4. **One visible decision per normal item.** Tapping the body opens details. A separate action uses the existing next-step handler. Keep independent alternatives when declining, disputing, refusing, extending or refunding matters. Fold only secondary facts. Open a section automatically if it contains an error or a deep-link target. Preserve essential warnings, exact amounts, dates, rejection reasons and busy feedback.
5. **Localize behavior as well as labels.** Author all copy in `mobile/lib/l10n/app_{en,fr,ar}.arb` with placeholders, plurals and accessibility labels. Generate the Dart output. Use Money.format, LocaleFormats, existing place clocks, weight and route helpers. No string concatenation for translated sentences. Preserve typed text on locale changes. Mirror direction, rail, arrow, focus order and back affordance in Arabic. Isolate mixed-direction names, currencies, tracking numbers and times. Never mirror the order of code digits.
6. **Honor actual state.** Use existing providers, route guards and mutations. The preview fixtures are independent examples. No example amount, deadline, flag, verification, code or action is a production default. No speculative loading data. Keep idempotency, conditional fields, error mapping, list paging, account cache isolation and network request budgets unchanged.

## Delivery order

Each package is a separate reviewable change against the owner's designated branch. Complete package 0 first. Packages 1–4 can then be reviewed independently. Package 1 establishes the compact private parcel treatment used later. Package 2 establishes the public list layout. Recheck callers before modifying shared widgets. Remove replaced presentation in the same change. Do not open a release, deploy, switch features, or change branches as part of this design exercise.

Paths below are relative to [mobile/lib/features](../../mobile/lib/features) unless stated. Named tests under [mobile/test](../../mobile/test) are starting points, in addition to the full gate.

### 1 · My parcels and progress

[Normal](screens/parcels-en-light.png) · [Exceptions](screens/exceptions-en-light.png) · [French](screens/parcels-fr-light.png) · [Arabic dark](screens/parcels-ar-dark.png)

- Start at [MyParcelsScreen._entries and _buildCard](../../mobile/lib/features/parcels/my_parcels_screen.dart). Keep sender filtering, request and deal joins, deduplication, existing Active and History rules, refresh and incremental history. Keep the title fallback through stored product labels. Do not use raw catalogue keys or record IDs as labels.
- Restructure [ParcelCard](../../mobile/lib/features/common/delivery_card.dart) to put the icon and name beside weight, then the route and a short progress summary, then one wrap-safe status and action row. The sender should always have a type cue. Keep cached images available in details. Use flags only for supplied, supported country codes. Keep city names readable without flags. Preserve traveler context when relevant, especially if similar parcels share a route.
- Reuse [dealNextStep and openNextAction](../../mobile/lib/features/common/next_step.dart), status_copy.dart, and [existing timeline concepts](../../mobile/lib/design/components/timeline.dart). Add only the compact horizontal presentation needed here. Map typed states in the existing presentation layer, never compare localized strings. Give the rail one accessible summary such as “Picked up, step 4 of 5. On the way.” Exclude decorative lines and repeated node icons from focus. The dots are informational, never buttons.
- Audit other ParcelCard users in `trips/my_trips_screen.dart` and `journeys/journey_detail_screen.dart`. They need traveler actions and chat. Do not introduce sender progress, sender reveal actions or loss of contact shortcuts there.

| Authoritative situation | Visible progress | Action or explanation |
|---|---|---|
| Awaiting initial payment, pending approval, rejected, refund pending or refunded | Replace rail with exact status | Resume checkout only when allowed. Keep review reason and refund state distinct. No “Posted” for unpaid or unapproved parcels. |
| Open and listed, no accepted deal | Posted complete, Finding current | Find travelers or show who is considering the request. An unanswered ask or interest does not mean Matched. Show deadline if available. |
| Open and deadline passed | Decision replaces rail | Open existing extension or refund flow. Show actual automatic refund date when provided. Preserve any restricted action. |
| Confirmed match, pickup outstanding | Matched current | Show recipient, funding recovery, waiting or pickup action exactly as supplied. Never infer permission from this step. |
| Confirmed pickup, delivery outstanding | Picked up current | Show in-transit status. Only an authorized sender can open the reveal flow. Use the locked presentation until the server permits reveal. |
| Confirmed delivery, protection or completion | Delivered reached | Keep protection distinct from settlement. Show rating only when eligible. History may use a compact terminal label. |
| Problem, dispute, cancellation, expiration, inconsistent or unknown data | Exception takes priority | Show the actual problem or neutral state, safe detail or retry. Never complete the rail by default. |

**Important safeguard.** At this revision `dealNextStep` ends with a delivered fallback. A new rail must require explicit delivery evidence. Test unknown, contradictory and request-only records. Preserve the existing action authority. If the shared behavior needs changing, isolate that decision for separate review. No milestone is earned by elapsed time, traveler progress, local tap or payment-provider return.

**Done when** three sample cards fit, card tap and action have distinct accessible targets, a long route wraps, status is consistent in detail, and locked, unknown and dispute fixtures show no misleading action. Extend `ux_lists_test`, `ux1_list_projection_test`, `ux_parcel_workspace_test` and `k5_list_paging_test` with all rows above, both roles and missing fields.

### 2 · Find parcels and the public list

[Results](screens/browse-en-dark.png) · [No results](screens/empty-en-light.png) · [Arabic](screens/browse-ar-light.png)

- In [browse_screens.dart](../../mobile/lib/features/discovery/browse_screens.dart) shorten the header and three default control labels. Retain “Pickup on or after” as the full semantic label and picker explanation. Use the filter icon for category selection when the catalogue is available. Keep active category visible and individually clearable. Selected cities wrap or take a second line. Preserve scroll and search state, alert focus, clear-all and journey context.
- In [discovery_widgets.dart](../../mobile/lib/features/discovery/discovery_widgets.dart) pair title and type glyph with `totalOfferedReward`. Keep origin and destination prominent, then fragile if present, pickup in the origin clock, sender first name or approved avatar and deadline in the destination clock. Deduplicate identity and category only when they say the same thing. Preserve document-specific weight behavior, optional fields, full screen-reader description and the safety menu in preview.
- Reuse `RequestCard.categoryKeys`, already watched catalogue roots and the allowlisted `parcelCategoryIcon` currently in `requests/product_editor.dart`. Move that mapping to one shared location and update its existing users. Resolve the root icon actually available. For mixed categories use a generic parcel cue plus localized category summary. For missing catalogue data use `itemCategoryIcon` or the existing generic icon. The headphones example illustrates an available matching token. Never guess a subtype from a title or fetch private products for a public listing.
- Check all RequestListingCard callers in Browse, Home listings and person detail. CompatibleRequestCard has a separate private candidate model. Preserve its eligibility, passed pickup warning and minimum information. No invented reward. Keep “I can carry this” as interest only.

**Done when** the three unselected filters fit, type icons remain meaningful without a network response, amounts align, long places and cross-day pickup ranges survive, alert confirmation is explicit and no public view exposes tracking, proof, contact or exact pickup details. Cover `l2b_browse_test`, `l2b_home_discovery_test`, `l2b_layout_test`, `parcel_catalogue_test`, `setup_alerts_test` and `l12b_proposal_deadline_test`.

### 3 · Journey and My trips

[Scheduled](screens/journey-en-dark.png) · [Booked](screens/active-en-light.png) · [Trip details](screens/trip-info-en-light.png) · [My trips](screens/trips-en-dark.png)

- In [journey_detail_screen.dart](../../mobile/lib/features/journeys/journey_detail_screen.dart) change the owner summary, leaving public preview separate. Use the same flight header on empty and booked journeys, with totals on the empty version and the boarding row on the booked version. For a booked trip, show each city and local time in the header. Share a date only when both local dates agree. Keep the flight or transport identifier, publication status and live update affordance. Keep intermediate stop names and changes of mode in order. For five or more legs summarize the middle with a count and an accessible full route in Trip details. Never hide an active stop, required ticket, pending change or missed connection warning.
- On Deliveries, put urgent issues first. Then group pickups by the existing stage. Give each card a type icon, title, contact, weight when available, chat shortcut when permitted and the existing next action. A confirmation opens the authorized handover flow. It cannot directly confirm collection. Omit duplicate place names only for a known single leg when both pickup and drop-off match the displayed route. For partial routes, multiple stops or ambiguous endpoints, retain the parcel’s own route and relevant timing.
- Move booked-trip totals, airport details and progress history to the existing Trip details tab. This is a change in placement only. Preserve details and live controls for unpublished or otherwise tabless states. Reuse existing counts, active-delivery selection and `sumMoneyByCurrency`. Keep booked, collected and delivered distinct. Show separate currency totals and allow another line. Never turn a loading or unavailable total into zero.
- In [progress_widgets.dart](../../mobile/lib/features/journeys/progress_widgets.dart) show the currently actionable leg and one short explanation about sender visibility and payments. Keep reported events accessible, undo and snooze when available. While boarding is locked, show the local opening time next to the delay action. When eligible, switch the hint to the existing boarding control in the header, on every tab. Show the effect on senders and payment before reporting. Never bury an immediate action or blocker in Trip details. Preserve report, estimate and delay permissions independently. A reminder landing on a particular leg must open that leg.
- Keep Deliveries, Offers and Trip details with their counts, stop filters and existing priority. Put issues before collection. Keep empty offers navigation and Find parcels for a live journey with `carryJourneyId`. Preserve refresh, pause, blockers and post-publication alert invitations. In `trips/my_trips_screen.dart`, retain the difference between booked, to collect and in care. Keep Manage trip opening the existing route.

**Done when** single and multi-leg examples, pending proof, paused and finished trips, multi-currency earnings, unavailable actions, errors and zero bookings are understandable in both themes. Exercise `ux_trip_dashboard_test`, `ux_lists_test`, `ui01_trip_details_test`, `st_journey_timing_test` and `l9b_problems_route_changes_test`.

### 4 · Profile and account navigation

[Verified](screens/profile-en-light.png) · [Setup required](screens/setup-en-light.png) · [Public](screens/public-en-light.png) · [Private](screens/private-en-light.png) · [Visitor view](screens/person-en-light.png) · [Alerts](screens/alerts-en-light.png)

- In [profile_screen.dart](../../mobile/lib/features/profile/profile_screen.dart) reduce the overview to photo and edit affordance, name, one verification cue, rating and completed deliveries. Show no-review copy or unknown values truthfully. Keep photo notices directly below. Both existing public-profile shortcuts call `openPublicProfile`. Consolidate them into a single “Public profile” row with “Visibility and usual routes” underneath.
- Keep identity status and email separate. Surface a required email action or blocked traveler setup near the top, followed by any other required step. Do not imply every sender must verify ID. Provide access to ID setup even without a current trip. Pending is informational. Rejection shows the supplied reason and retry if allowed. Do not render a second verified card.
- [Notification settings](help.png) in `profile/notification_settings_screen.dart` need one device card above account preferences. Show the matching action for the phone state, including requesting permission, opening settings, pending registration or retry. Only show an active member status after registration. Keep unavailable and guest variants and recheck after returning from settings.
- Bind Messages and Parcels and trips to the two existing preference flags. Show essential alerts as a read-only status from the response. Preserve account choices when permission changes. Disable edits while saving, refetch on success and keep prior values on failure. Cover guest access, denied permission, retry, saving and recovery in `phase8fd_push_test` and `n1_notification_recovery_test`.
- Keep Earnings and payouts plus Payout methods together. Group alerts, push settings, language, appearance and blocked people below. Preserve guest-specific help, legal links, support, app version, logout, deletion and return to the originating tab. No new settings hierarchy.
- In [public_profile_screen.dart](../../mobile/lib/features/discovery/public_profile_screen.dart) bind the switch to `OwnProfile.isDiscoverable`. Respect server visibility separately. Preserve the disabled screen, staff-hidden reason, pending save and unknown or unavailable states. Only describe a profile as visible when the server agrees. Keep the privacy explanation accessible before opt-in.
- Show public first name, approved photo or fallback, membership date and available trust facts once. Render usual routes once with a count, bidirectional markers, removal and Add up to the existing limit of three. Preserve confirmation, duplicate checks, loading and error feedback. Test zero and three routes, rejected updates and empty ratings.
- On another member’s page lead with public identity and relevant listings. Keep reviews, route alerts, reporting and unavailable states. Route alerts keep add, remove, subject, kind, limit and confirmation. Do not add a pause capability.

**Done when** each destination has one obvious entry, a verified account sees no repeated ID status and setup failures are actionable. Confirm guest, unverified, pending, rejected, verified, photo failure and offline states. Cover `ux_profile_test`, `profile_passport_test`, `p3b_profile_photo_test`, `u2_profile_photo_sheet_test`, `l2b_person_profile_alerts_test` and `egs_guest_mode_test`.

### 5 · Home, private parcel details and matching

[Home](screens/home-en-light.png) · [Posted](screens/request-en-light.png) · [Deadline](screens/deadline-en-light.png) · [Matches](screens/travelers-en-light.png) · [Decision](screens/offer-en-dark.png)

- Follow packages 1–3. In `home/home_screen.dart` trim repeat explanations from returning-member tiles. Keep both entry actions. Use compact action rows with role, parcel, route and one next action. Preserve attention order, view-all, pull-to-refresh and mounted discovery sections. Keep the app mark and header, setup prompts, guest education and event badges. Check Home does not refetch on scroll.
- In `common/parcel_context.dart`, `requests/request_detail_screen.dart` and `deals/deal_screen.dart`, remove repeated headings and status sentences. Share identity and stage where applicable. Keep role, authorized tracking and copy, one next action, contact and help. Keep actual handover information visible when needed. Details, price, dates, recipient and history can fold. Show price changes, deadline action, approval, issues and required consent immediately.
- In `requests/discovery_screen.dart`, `common/traveler_candidate_card.dart` and `offers/negotiation_screen.dart` use the same order for people, route, local time and fixed reward. Preserve fit reasons, capacity, trust, deadline, sorting, partial differences, change preview, opt-in, missing currency and stale offer recovery. Never suggest a partial trip already fits. The sender alone starts a request. No negotiation or bypass.
- In the deadline branch preserve the actual extension window, Boost continuity, any server-provided refund amount and date, and separate confirmation. Do not offer a refund while an incompatible operation is pending.

**Done when** an active task reaches the same authorized action from Home, list, push and detail. Open, waiting, declined, incompatible, expired, approved, rejected and refunded examples each have clear copy. Test `ux_home_test`, `home_scroll_test`, `ux_attention_badges_test`, `ux_parcel_workspace_test`, `find_travelers_partial_test`, `ux_offer_payment_test` and `k5_request_budget_test`.

### 6 · Posting forms, sign-up and proof

#### 6A · Send a parcel

[Start](screens/parcel-start-en-light.png) · [Route and dates](screens/parcel-dates-en-light.png) · [Categories](screens/parcel-types-en-light.png) · [Item](screens/parcel-item-en-light.png) · [Documents](screens/parcel-docs-en-light.png) · [Review](screens/parcel-checks-en-light.png) · [Expanded review](screens/parcel-review-en-light.png)

- In [request_create_screen.dart](../../mobile/lib/features/requests/request_create_screen.dart) group Route and Timing first, then Parcel, then Review. Update `_fieldsByStep`, `_localProblems`, `_lastStep`, reveal state, draft checkpoints, restored step, prefill, quote seeding and error focus together. A missing photo returns to Parcel. A deadline refusal opens timing on the first page. Keep the server error fallback and final check of every required field.
- On a blank form, offer recent pairs from current-account history already loaded through `myRequestsProvider`. Deduplicate ordered canonical city pairs. Skip missing or invalid places. Keep individual city shortcuts and search. Feed both endpoints to the existing place handlers. A trip prefill takes priority and keeps forward stop restrictions. Never overwrite a draft or copy dates, contents, media, amounts or consent.
- Show timing choices on the same page once both cities are known. Keep cities editable. A destination change must invalidate stale pricing and refresh the destination catalogue. Recheck dates in their local zones and show any conflicts beside the relevant controls.
- In `product_editor.dart` summarize a finished line by category, quantity, total weight and total value. Invalid or incomplete items stay expanded. Distinguish the traveler-facing item photo from reviewer-only product proof. Keep catalogue constraints, descriptions, special warnings, conditional dimensions, units, retry and privacy.
- Build category tiles from the active destination catalogue. Keep required subtypes, Change, Add and Remove. Show the selected product’s fields in place. Stack the three numeric fields when space is tight. For direct documents use the configured envelope weight and retain the item photo. Omit title, size and fragility only under the existing envelope-only rule. Apply the packaging rules below. Always open partial or invalid measurements for correction. Keep product descriptions, handling notes and size pricing help accessible.
- Reuse [pickupQuickWindowsIn and deadlineEndOfDayIn](../../mobile/lib/features/requests/request_quick_times.dart). Offer Today when a valid quarter-hour remains, Tomorrow, Next 7 days and Choose dates in the origin clock. Retain individual From and Until edits. Once pickup has an end, offer Same day, Next day, Within 3 days and manual choice in the destination clock. Keep invalid deadlines unavailable. Recheck after changing the window. Test late evening, different local dates, daylight saving transitions and custom times. Preserve server validation. On review show price, fee, total and every required acknowledgement with its link. Do not turn a set of separate consents into a single checkbox.
- Make the Review summary expandable. Edits follow the current validation path, including quote freshness and required declarations. Use actual money amounts and stack wide values. Payment and any required approval still precede publication.

##### When to ask for size

[Compare packing states](packing.png) · [Electronics](screens/parcel-electronic-en-light.png) · [Documents](screens/parcel-docs-en-light.png)

Ask once for the whole packed parcel on step 2. A small T-shirt and a winter coat can both be clothing. The contents alone cannot describe how much room they take.

| Decision in order | What the sender sees | Dimensions sent |
|---|---|---|
| Envelope only | No packaging question | Omit all three |
| Any electronics line | Show Packed size directly | Required |
| Everything else | Ask “How is it packed?” with no preselection | Small, no box skips measurement. Boxed or bulky requires size. |

- Use “Small, no box” for compact items like folded T-shirts. If the parcel is rigidly boxed, cannot fit within the small preset or is bulky even in a bag, select “Boxed or bulky”. Do not guess based on weight. The small unboxed answer omits measurements. Never invent shoebox dimensions for a T-shirt.
- For a required size, show Small (30 × 20 × 15 cm), Medium (40 × 30 × 20 cm) and Exact size. Label presets with the dimensions they actually submit. Offer exact dimensions even for a smaller package. Use the outside length, width and height of the finished package. A long narrow package that exceeds a preset side needs exact entry.
- In [the Flutter form](../../mobile/lib/features/requests/request_create_screen.dart), use one shared rule for visible fields, validation, quote inputs and submission. Keep the packaging answer in the local draft. Recheck after adding or removing lines, invalidate stale quotes, suppress inactive dimensions and require confirmation of measurements after changing the contents. A partial set must open the editor and block continuation. Restoring a draft must restore the applicable state.
- [Current server validation](../../backend/monolith/apps/parcels/products.py) already rejects dimensions for envelopes and requires them for electronics. The old box category [is rejected by the catalogue tests](../../backend/monolith/apps/parcels/tests/test_parcels.py). Keep the item category. The current API can receive all three dimensions or none for clothing, so it cannot infer that the sender selected bulky. For server enforcement, include the same explicit packaging choice in quote and create inputs and validate it in the shared product validator. Require all dimensions for declared bulky parcels and never let a compact answer override electronics. This is a proposed contract change requiring approval before implementation.
- [Pricing](../../backend/monolith/apps/matching/pricing.py) already takes the higher of actual and volumetric weight and rounds up to the configured step. For a 2 kg coat, 50 × 30 × 20 cm divided by the example divisor 6,000 gives 5 kg. Show the returned amounts and [SizePricingNote](../../mobile/lib/features/common/size_pricing_note.dart) before payment. Never compute a local charge. The traveler’s weight allowance uses actual mass. [Size limits](../../backend/monolith/apps/parcels/services.py) use the individual sides. Missing measurements currently mean unknown size and pass the size filter. Do not label that as verified fit.
- Test compact and bulky examples of the same category, envelopes mixed with electronics, no selection, preset to exact, clearing dimensions, stale quotes, and pricing where real mass wins. Verify that an oversize light item fails a traveler’s smaller size limit when measured and that actual capacity still uses real mass.

#### 6B · Add a journey

[Route](screens/trip-start-en-light.png) · [Flight](screens/trip-flight-en-light.png) · [Connecting drive](screens/trip-drive-en-light.png) · [Capacity](screens/trip-space-en-light.png) · [Meetup times](screens/trip-meet-en-light.png) · [Review](screens/trip-review-en-light.png)

- In [journey_form.dart](../../mobile/lib/features/journeys/journey_form.dart) group the six validation sections into four visible creation steps. Keep Route and Transport and times separate. Combine What you carry, Capacity and Pickup times on one page. Review remains last. Keep the shared edit flow stable. Preserve all section checks in `_next`, step jumps, final validation and `journeyFailureStep`. Map each section to its page. Open the relevant editor before scrolling to a rejected field.
- In [journey_route_steps.dart](../../mobile/lib/features/journeys/journey_route_steps.dart) offer eligible direct journeys already loaded for this account only on a blank start. Reuse canonical cities only. Skip absent data without fetching. Keep Direct and With stops, add, reorder, remove, continue and the confirmation before dropping stops. Group each leg’s airports, flight number, duration and local arrival. Keep transfer rules, recalculation, per-leg capacity, route pair presets, category preferences, optional stop settings, sea switch and proof reset warning. Preserve draft restoration and navigation to the first bad step.
- Get available modes from [transport rules](../../mobile/lib/domain/transport_rules.dart). Jijel to Paris shows Flight only. After departure, render [journeyDurationChips](../../mobile/lib/features/journeys/journey_route_draft.dart) for the chosen mode through `formatDuration`, plus Other. The flight example gives 1 h, 1 h 30, 2 h, 2 h 30, 3 h and 4 h. Keep the editable arrival and local date visible after choosing a duration.
- For a connecting leg separate waiting time from time in transit. In the Paris to Lyon example the gap starts at the previous arrival, with On arrival, 30 min, 1 h, 1 h 30, 2 h, 3 h and Other. Drive durations are 30 min, 1 h, 2 h, 3 h, 4 h, 6 h, 8 h and Other. Keep the existing recalculation path for a departure earlier than the previous arrival. Test edits to the preceding leg and a connection crossing midnight. Compare the final itinerary and payload with the current wizard.
- In [journey_form_steps.dart](../../mobile/lib/features/journeys/journey_form_steps.dart) offer 1, 2, 5 and 10 kg as proposed shortcuts into the editable shared weight. Leave it blank until chosen. Preserve decimal entry, parcel limits and per-leg options. Show actual category, size and fragile selections. Open blocked choices when required. For trips with stops, keep route pair controls above capacity and preserve last-pair protection. Derive meeting stops after changes to these pairs.
- Show “Agree in chat” only when no window is set. Keep saved times visible. The optional editor supports one or two hours before departure or after final arrival, custom times, notes and removal. Preserve relative times after edits. Review must include applicable exclusions, per-leg values and selected windows. Save journey still creates a draft followed by the existing proof, verification and publish checklist.
- Exercise both starts with and without history. Compare identical inputs against the current forms, including local time instants, route IDs, product lines, pricing inputs, proof and categories. Test editing after review, Back, resume, a rejected field in a folded section and duplicate taps. Keep coverage for every original validation section.

#### 6C · Sign-up and proof

[Ticket](screens/proof-en-light.png) · [ID](screens/identity-en-light.png) · [Account](screens/signup-en-light.png)

- In `kyc/kyc_screen.dart` and `journeys/leg_proof_screen.dart` show what remains to upload, accepted formats and exact rejection reason. Selected, uploading, submitted and approved must look different. Preserve existing camera, picker and retry behavior.
- In `auth/` streamline task headings and helper copy after testing guest return paths. Keep provider availability, password reveal, required fields, legal acceptance, OTP recovery, pending verification and protected errors. Field sketches indicate hierarchy. Use actual editable controls, labels, autofill, inline errors and password visibility in production.

**Done when** a user can correct any invalid step without losing a valid input or attachment. Test draft, resume, rejection, upload failure, server field error and large-keyboard flows. Extend `parcel_product_editor_test`, `parcel_approval_test`, `st_request_posting_test`, `phase_j7a_request_create_ux_test`, `r3_journey_steps_test`, `r3_journey_form_model_test`, `signup_contract_test`, `egs_social_sign_in_test` and `a1_terms_test`.

### 7 · Money surfaces

[Payment](screens/payment-en-light.png) · [Earnings](screens/earnings-en-dark.png) · [Payout methods](screens/payouts-en-light.png)

- [Boost in French](boost.png) uses the existing form and pending payment states. Lead with the benefit for a first Boost. For an increase, lead with the active bonus and amount paid including fees. The selected amounts are sample choices. Preserve owner and eligibility checks, policy limits, custom input and increases only. Hide presets outside the permitted range. Keep the paid fee breakdown and history where available, ranking limited to compatible travelers, refund terms and extension rules accessible in labeled rows.
- On review show the current bonus, proposed total, traveler total, incremental bonus, fee difference and amount due from the server. For the fixture, €5.01 becomes €10.00 and €4.99 plus €1.24 is due. Keep enabled EUR and DZD options, allowed guest checkout and recovery of an existing quote. Editing follows the current pending-payment rules. Reuse the verified receipt and refresh Boost state before showing activation.
- Treat this as a dedicated money review. Start with `requests/posting_payment_screen.dart`, `requests/checkout_section.dart`, `common/payment_result.dart`, `requests/boost_screen.dart`, `deals/payment_screen.dart` and both guest payment surfaces. Reuse money components, provider state, failures, pending checks and recovery. Keep full payment before publication, including any separate review gate. A provider redirect never establishes success.
- In [checkout_section.dart](../../mobile/lib/features/requests/checkout_section.dart) expand `_GuestLinkAction` into one secondary, full-width target. Suggested explanation below “Someone else can pay” reads “Share a payment link with someone you trust. They don’t need a Wassla account.” Keep the sender’s pay action primary. Reuse the existing eligibility, share and manage branches, refresh behavior, privacy sheet and hidden states. Opening the sheet must never charge or mark the parcel paid.
- Keep the traveler amount, fee, final total and selected provider charge visible together. Preserve server-snapshotted exchange details, paid Boost and increment, fee difference, guest link scope and expiry. A failed, checking, partially settled or stale payment gets the already supported next step. Never create a second payment to simplify the flow.
- In `profile/payouts_screen.dart` keep each currency and existing bucket separate, including held and expected. Preserve history loading, rail, status, delivery reference and timestamps. `payout_methods_screen.dart` keeps preference scope, blocked reasons and permitted actions by method. Distinguish Stripe, manual euro and DZD. `payout_detail_screen.dart` surfaces destination confirmation or hold above settlement events.
- Group fields in `eur_manual_setup_screen.dart` and `dzd_setup_screen.dart`. Preserve server-supported countries, Arabic hints, fee notices, consent, masked identifiers, account changes, evidence restrictions, document limits, submit-time upload and actionable errors. These screens never expose private evidence in list summaries.

**Done when** every amount and action is identical to the server-backed view for each fixture. Check enabled, unavailable, recovering, guest, held, dispute, alternate method, retry and return-from-provider cases. Use `fp_sender_fixed_price_test`, `fp_deal_payment_test`, `p2_payment_recovery_test`, `boost_payment_test`, `guest_pay_test`, `manual_eur_payout_test` and `f2_payout_evidence_test`.

### 8 · Handover, schedule changes and help

[Recipient](screens/recipient-en-light.png) · [Ready](screens/deal-en-light.png) · [Traveler pickup](screens/pickup-en-dark.png) · [Locked](screens/locked-en-dark.png) · [Dispute](screens/dispute-en-light.png)

- In `deals/recipient_screen.dart` keep the code destination explicit. Only fold optional, empty, valid inputs. In `pickup_screen.dart` and `delivery_screen.dart` keep role-specific reveal versus entry, safety instructions, rate limits, lockouts, rotation confirmation and post-action navigation. Use existing code components. Never place a code on a list, in chat or in preview data.
- Keep the sender's 30-minute delivery lock after pickup. A displayed countdown cannot enable reveal on its own. Refresh authorization and handle late responses. The traveler can only submit the recipient's code. Keep the 48-hour protection window, payout state and dispute freeze separate from physical delivery.
- Keep `problems/problem_widgets.dart` reachable near the action. Preserve refusal, no-show eligibility, reporting, support and dispute as different outcomes. A report cannot move payment or advance progress. For `disputes/` lead with status, affected money and required evidence, then notes and history. Keep evidence limits, partial upload recovery and decision details.
- [Schedule changes in French](schedule.png) start in `journeys/change_times_screen.dart`. Keep one editable date and time pair per leg with the existing pickers, locked fields and stop restrictions. Leave review disabled until a change is made. Render the server preview with required consents separate from notifications, affected parcels, exact notices and the optional note when applicable. Keep immediate application, waiting for consent and withdrawal distinct. Explain cancellation responsibility before sending.
- In `deals/schedule_change_answer_screen.dart` put pickup and arrival side by side with their previous values. Group by date only when all local dates match. Otherwise show each date with its own time. Keep the deadline and reason visible, including deadline breaches. Collapse repeated leg detail. Preserve the traveler note. Use server consent, status and permitted actions for each role. Already collected parcels keep their protection and allowed help actions without a vote.
- Refusal still needs confirmation and leaves the delivery active. Refresh after answering. Show a fresh cancellation quote only after a confirmed refusal while waiting. Keep responsibility, compensation, fees, any refund, unavailable and moneyless states intact. Cancellation has its own route and confirmation. Keep a permitted change of mind reachable.
- [Open a dispute](screens/problem-fr-light.png) in `disputes/dispute_open_screen.dart` starts with the parcel reference, role and server deadline when available. Keep the existing required category sheet with role-specific options and the validated description with its 2,000-character limit. Show when both sides can provide evidence. Put one role-specific payout hold and refund warning directly above submit. At large text sizes or with the keyboard open, allow the warning and action to scroll together. Preserve duplicate, unavailable, expired, existing-case, support, validation and retry handling. Test sender and traveler, both empty and completed, plus a window closing during submit.

**Done when** neither role can see the other's controls, a stale screen never exposes a forbidden action and help remains available before confirmation. Test 29 versus 30 minutes with denied and permitted payloads, open disputes, rotation, refusal, cancellation and delayed schedules. Use `ux_handover_test`, `ux_discovery_problems_test`, `w5_dispute_role_test`, `l9b_problems_route_changes_test` and `l13b_reviews_test`.

### 9 · Messages, notifications and final consistency

[Inbox](screens/messages-en-light.png) · [Conversation](screens/chat-en-dark.png) · [Notifications](screens/notices-en-light.png)

- In `chat/chat_list_screen.dart` wrap each conversation in one `AppCard` with `AppSpace.lg` padding and the same gap between cards. Keep one tap target per conversation and preserve existing semantics, scroll position, keys and paging. Show avatar, name, timestamp, preview and unread count above a hairline. Place role, parcel and route below so two conversations with the same name remain distinguishable. Let long text wrap without covering the badge. Use the existing perspective colors and role source for the new icon and text in both places. Preserve unread emphasis independently of the role. In `chat_thread_screen.dart` condense the context strip with a clear expand action and preserve the existing delivery link, unread behavior, resend, report and block controls. Keep the warning above the composer without obscuring the last message. Preserve closed or blocked status and read-only behavior.
- In `notifications/notifications_screen.dart` use date headings across page boundaries without reordering. Keep full timestamps available, action-needed separate from unread, current and historic feeds, mark-all-read, pull-to-refresh, deduplication and exact deep links. Keep permission and registration recovery in notification settings.
- Finish the audit's Refine items within their existing files. Use the Keep rows as regression cases. Check guest and member help exits, location pickers, disabled features, language changes, notification prompts, public reviews and destructive confirmations.

**Done when** message context expands, the keyboard never covers the composer, and a notification opens the intended current record or explains its absence safely. Use `ux_messages_test`, `p3b_chat_list_photo_test`, `phase8ff4_chat_test`, `a2_report_block_test`, `canonical_place_picker_test`, `r3_place_names_test` and the navigation suite.

## Gate for each implementation package

| Check | Acceptance |
|---|---|
| Accessibility | One semantic target for card body, separate labeled actions, reading order follows the locale, focus returns from sheets, 48-pixel targets. Verify contrast in both themes and reduced motion. At large text replace the five labels with a clear current-step summary and accessible full progression or use a vertical list. No tiny text or lost labels. |
| Layout | EN, FR and AR at 320, 360, 390 and 411 logical pixels, landscape, Android gesture inset and iPhone home indicator. Normal, 1.6× and 2× text. Test keyboard up and down, scroll to the last action, sheets and long mixed-script locations. No overlap, clipped actions or broken words. |
| States | First visit, populated, skeleton, empty, disabled by policy, offline, permission denied, retry, stale response, validation, pending submission and duplicate tap. Separate empty from no filter matches. Preserve edits and focus. |
| Behavior | Compare the same input fixtures before and after. Preserve route names, navigation/back, counters, pagination, sort order, request budget, action permissions, amounts and privacy boundaries. Verify no public tracking, pre-funding exact location, code leakage or client-derived success. |
| Evidence | Record current and new captures at 360 pixels in English and Arabic for each changed surface, plus French for dense copy, both themes for key flows and keyboard states for inputs. Add screen-reader and real-device evidence before release. |

From `mobile/`, run the existing checks on the full app for each Dart or ARB change.

```powershell
flutter gen-l10n
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test
```

Include `ux_matrix_test`, `ux_scenarios_test`, `navigation_and_rtl_test`, `no_bottom_overlap_test`, `arabic_dates_and_digits_test` and `test/design/`. Add explicit tests for each new presentation branch. Preserve test intent and strength when owner-approved wording or layouts change. Never skip a failing case. For future implementation record package evidence, phase notes and the gate review per repository policy. Require all CI checks, including Schema drift, before any approved merge. No deployment or app build is included.

## Review before rollout

Use the same realistic synthetic cases on the old and proposed UI. Ask a sender to find the pickup-ready parcel, explain a locked code and recover an expired request. Ask a traveler to compare three rewards and pickup windows, identify the next collection and find the delay action. Ask both to locate payout methods and change language. Record wrong first taps, requests for explanation, time to identify the next action and any missing safety detail. Repeat with a French reader, an Arabic reader and enlarged text. Treat a mistaken handover, misunderstood charge or unavailable recovery path as a blocker.

**Style A preview checks.** All 80 Flutter preview tests passed in an isolated rendering copy, covering 396 gallery renders and the other French views. The French PDF has 109 pages with 246 internal links. The gallery opened at 390 and 1440 pixels and all images decoded. The primary, secondary, delay and selected-tab text and fill pairs in the table measure at least 5.16:1 in both themes. Full accessibility testing remains part of implementation.

**Earlier design checks.** The gallery has 66 views in three languages and two themes, including four earlier form examples, plus 18 current captures. Six Flutter preview tests covered the initial 13 creation states per language and theme. Six additional tests covered compact packaging, bulky parcels, electronics and the size pricing explanation. Checks include the timing options, duration labels, capacity shortcuts, document exclusions, flag dimensions and five review confirmations above the footer for the sample. Browser checks at 390 and 1440 pixels opened all groups and comparisons and decoded 396 unique renders. Six preview tests covered four Boost states. Six more covered five schedule states, the empty and filled dispute form and two notification states. The nine latter examples fit at the sample size in all six language and theme combinations. Existing app tests passed in groups of 71 for Boost and 109 for schedule changes, disputes, notifications and related scenarios. These tests exercise current production behavior. The design renders use fixtures. Earlier runs covered 452 and 311 targeted app tests with overlap.

These previews use synthetic fixtures. The tests establish the current behavior and verify rendered examples. Interaction parity still needs testing after implementation, including native pickers, keyboards, live providers, accessibility services, real devices and the full regression suite.
