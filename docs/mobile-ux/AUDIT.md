# Wassla mobile screen audit

[Open the design gallery](index.html) · [Implementation plan](PLAN.md) · [Four priority screens](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/overview.png) · [Previous revisions](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/revisions.png) · [Journey and Messages](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/journey-messages.png)

**Style A applies to all 59 routes.** Start with the [shared theme and components](PLAN.md#style-a-across-all-59-routes), then My parcels, Journey, Find parcels and Profile. They show the three patterns that will carry most of the redesign. List items should let people compare like facts. A delivery should make its next step obvious. Account pages should show outstanding work before settings.

![Proposed My parcels, Journey, Find parcels and Profile](https://github.com/is-bo/shiptripis/raw/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/overview.png)

## Creation flows

[Send a parcel](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/send-parcel.png) groups place and time choices together, keeping category selection and the item editor on the second page. [Add a journey](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/add-journey.png) combines shared capacity with visible preferences and optional meeting times. These changes remove one and two page transitions respectively on the path to review. They preserve the separate payment and publication flows. The proposed recent-route and weight shortcuts need implementation and usability testing.

## Evidence and scope

Reviewed all 59 GoRoute declarations in [the mobile router](../../mobile/lib/app/router.dart) at `codex/wassla-next` commit `94e2fad9`, plus the shell, shared components, forms and task sheets. The table counts distinct route registrations including shared screen classes. Fallback pages and sheets sit outside that count. This covers the consumer Flutter app, including guest flows. The web site and staff console are separate products.

I inspected source, state branches, localization and tests. I also generated 18 current examples for comparison using the branch's Flutter widgets and synthetic fixtures. The [gallery](index.html) shows 66 design states, including four earlier form examples. Each is a first viewport in English, French and Arabic, light and dark, at 360 × 760 logical pixels. The images are Flutter widget renders using the app fonts, navigation and proposed Style A theme tokens. They illustrate layout and copy. They do not drive a real account. Current captures can use different data, bare screens without the tab shell, or a different theme. These are design observations, not user-study results or timings.

| Evidence on this branch | Design decision | What should be immediately obvious |
|---|---|---|
| [My parcels](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/current/parcels-en.png) stacks weight, a situation badge, then a button. The third parcel continues below the first viewport. | [Put weight beside title, route under it, one progress line and one action row.](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/parcels-en-light.png) | Which parcel needs me, where it is and what I can do. |
| [Journey](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/current/trip-dashboard-en.png) puts route and times in different rows. Multiple modes, counts, money and instructions compete above deliveries. | [Pair endpoints and local times. On booked trips prioritize deliveries and move totals into Trip details.](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/journey-en-dark.png) | When I depart, what I have booked and whether I can update senders. |
| [Find parcels](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/current/browse-en.png) has a two-line heading, partially visible pickup filter, repeated category and reward midway down each card. | [Use a short heading, type glyph, aligned reward, route, pickup range and deadline.](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/browse-en-dark.png) | Whether the parcel fits my time and route, and what I would earn. |
| [Profile](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/current/profile-en.png) shows verified identity twice. Its overview and preferences also lead to the same public-profile editor. | [Use a compact identity block and one public-profile destination.](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/profile-en-light.png) | What is verified, what is outstanding, where to manage payouts and preferences. |
| [Public profile editor](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/current/visibility-en.png) puts two lists of explanations before the switch, then repeats the routes in a preview. | [Start with visibility](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/public-en-light.png), one public card and one editable route list. [Keep privacy clear when switched off.](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/private-en-light.png) | Who can find me, what they see and how to change it. |
| [Delivery](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/current/delivery-sender-en.png) repeats the parcel title, then states readiness as both badge and headline. | [Group identity and progress, then give the handover instruction beside the code action.](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/deal-en-light.png) | Who should do what next, and when it is safe. |
| [Chat](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/current/conversation-en.png) starts with an expanded delivery summary and repeats role and route. | [Collapse the context and keep the code warning by the composer.](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/chat-en-dark.png) | Who I am talking to and which delivery we mean. |

## Screen decisions

The [French review PDF](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/Wassla-revue-mobile-FR.pdf) shows every route in Style A. The original comparison captures remain unchanged.

**Reshape** means change the information order or layout. **Refine** means a focused change within the existing structure. **Keep** means preserve the layout, apply the shared Style A theme and include it in regression testing. The proposed delivery order is in [the plan](PLAN.md). These are recommendations, not a commitment to rebuild every route.

### Entry and account access

| Route | Decision | First view and what stays |
|---|---|---|
| `/splash` | Keep | Retain session restoration and a clear offline retry. Do not mistake a network failure for sign-out. |
| `/how-it-works` | Refine | One benefit per existing chapter, short caption, visible advance and exit. Keep handover safety. |
| `/auth/continue` | Refine | One reason for signing in, then available provider actions, email and existing-account entry. Preserve intended return. |
| `/auth/sign-in` | Refine | Replace stacked stamp, heading and subhead with one task title. Retain password visibility, recovery and session messages. |
| `/auth/sign-up` | Reshape | [Fields first](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/signup-en-light.png), visible password rules and required age, terms and privacy acceptance. Keep provider alternatives when enabled. |
| `/auth/forgot` | Refine | One heading per phase, email then code and new password. Keep neutral responses, resend rules and error focus. |
| `/auth/verify-email` | Refine | Show destination, code field and next action. Put resend and expiry together. Retain newest-code guidance. |
| `/auth/name` | Keep | Single-field task. Preserve return handling and existing skip rules. |
| `/auth/terms` | Keep | Preserve legal text, links and explicit consent. Remove no disclosure to fit the screen. |

### Navigation, discovery and contact

| Route | Decision | First view and what stays |
|---|---|---|
| `/home` | Reshape | [Shorten both action tiles](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/home-en-light.png), then urgent work, current activity and Explore. Use country picker icons on Needs your attention rows. Keep guest, setup, discovery switches, matches and public-profile opt-in conditional. |
| `/parcels` | Reshape | [Five labeled stops](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/parcels-en-light.png) for normal progress. [Separate exception layout](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/exceptions-en-light.png). Retain Active, History, ordering, deduplication and pagination. |
| `/trips` | Reshape | [Route and date, then counts and one management action.](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/trips-en-dark.png) Keep draft blockers, paused status and unlinked deliveries. |
| `/chat` | Refine | [One card per conversation with name and preview first](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/messages-en-light.png), then a gold Sending or blue Carrying badge with a distinct icon, parcel and route. Preserve unread, closed and blocked states. |
| `/chat/thread/:matchId` | Reshape | [Fold delivery context](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/chat-en-dark.png) above messages. Keep an obvious route back to the delivery, safety warning, reporting, retry and blocked state. |
| `/notifications` | Refine | [Group adjacent events by day](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/notices-en-light.png) in existing order. Preserve unread, action-needed, history, mark-all-read and deep links. |
| `/discover/requests` | Reshape | [Type icon, reward, both country flags and times](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/browse-en-dark.png). Keep date, category, route, clear actions, focus from alerts, sender and safety menu. |
| `/discover/trips` | Refine | Reuse the compact filter row. Pair leg time with route. Retain available kilos, modes, traveler, trust and route preview. |
| `/discover/people` | Refine | Lead with first name, trust and usual route. Never substitute zero for no rating. |
| `/discover/people/:id` | Refine | [Put public identity, route and relevant trips above recent reviews.](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/person-en-light.png) Keep follow and reporting, unavailable and private states. |
| `/reviews/person/:id` | Keep | Retain rating summary, review list and moderation actions. Check long comments and hidden content. |
| `/reviews/trip/:id` | Keep | Same review surface with trip context. Preserve role and reporting rules. |
| `/location/pick` | Keep | Search and selected country remain prominent. Preserve city, airport and parent geography disambiguation, loading, keyboard and localized refresh. |

### Sending and matching

| Route | Decision | First view and what stays |
|---|---|---|
| `/requests/new` | Reshape | Three pages. [Pair cities and dates](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/parcel-dates-en-light.png), [ask about packaging only when needed](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/packing.png) and [review all five confirmations](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/parcel-checks-en-light.png). Retain custom times, catalogue requirements, photo, proof and current pricing. |
| `/requests/:id` | Reshape | [Show deadline and replies](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/request-en-light.png) above folded facts. [Expired open requests](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/deadline-en-light.png) need extension and refund decisions instead of discovery. |
| `/requests/:id/payment` | Reshape | [Reward, fee, total and actual charge](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/payment-en-light.png) together. Give guest payment a full-width option with one line of explanation. Keep provider eligibility, link management, approval requirement, recovery and payment-in-progress states. |
| `/requests/:id/discovery` | Reshape | [Compact candidates](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/travelers-en-light.png) with both country icons and direct matches first. State the needed change for partial matches. Keep sort, reason, capacity, trust, currency and confirmation. |
| `/requests/:id/boost` | Refine | [Show the active bonus, new total and exact incremental charge](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/boost.png). Keep compatibility, refund limits and verified-only activation. |
| `/matches/:id` | Reshape | [Request to carry](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/offer-en-dark.png) leads with parcel, person, deadline and fixed amount. Keep accept or decline, sender withdrawal, expiration, refusals and history. |
| `/guest/pay/:token` | Refine | Purpose, expiry, payer email if needed, exact charge and provider handoff. Keep warnings, single-purpose access and return states. No private identity or tracking. |

### Traveling

| Route | Decision | First view and what stays |
|---|---|---|
| `/journeys/new` | Reshape | Four pages. [Select a route](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/trip-start-en-light.png), [set transport and times](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/trip-flight-en-light.png), [confirm capacity and preferences](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/trip-space-en-light.png) and [review](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/trip-review-en-light.png). Keep connection and meeting times distinct. Preserve route choices, per-leg settings and publication checks. |
| `/journeys/:id` | Reshape | [Empty](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/journey-en-dark.png) and [booked](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/active-en-light.png) examples. On booked trips show the route once above pickups that share both endpoints. Keep delay and eligible boarding visible. Move totals, airports and progress history to [Trip details](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/trip-info-en-light.png). Keep owner and public views distinct. Preserve intermediate stops, stop filters, issue priority, offer counts and pause controls. |
| `/journeys/:id/edit` | Refine | Reuse the builder. Keep locked fields, dependent-booking blockers and proof-reset warning before save. |
| `/journeys/:id/legs/:legId/proof` | Reshape | [Leg and evidence checklist](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/proof-en-light.png) before upload. Preserve accepted types, pending or rejected reason, retry, replacement and closed upload. |
| `/journeys/:id/change-times` | Refine | [Edit local times](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/times-fr-light.png) and [review affected parcels](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/times-review-fr-light.png). Separate people who must agree from those only informed. Keep review, reasons and consequences visible. |
| `/kyc` | Reshape | [Document choice and outstanding photos](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/identity-en-light.png). Respect passport exceptions, selfie instructions, submission state and rejection detail. |

### Delivery and problems

| Route | Decision | First view and what stays |
|---|---|---|
| `/deals/:id` | Reshape | [One role-specific next step](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/deal-en-light.png), person, message and help. Surface urgent changes and problems. Keep tracking and handover details distinct from reported trip updates. |
| `/deals/:id/payment` | Refine | Retain settled and recovery routes. Show only amounts and available actions supplied for this delivery. Never infer a second payment. |
| `/deals/:id/recipient` | Refine | [Name, email and code destination](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/recipient-en-light.png). Keep language when offered. Expand optional inputs when populated or invalid. |
| `/deals/:id/pickup` | Refine | [Traveler entry](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/pickup-en-dark.png) and sender reveal remain distinct. Keep check-before-confirmation, refusal, missing recipient, rotation and lockout paths. |
| `/deals/:id/delivery` | Refine | Keep [sender lock](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/locked-en-dark.png), recipient instructions, traveler entry and post-delivery protection separate. No traveler reveal. |
| `/deals/:id/cancel` | Keep | Preserve quote, fee, compensation, refund and final confirmation. Collapse no consequence or refusal. |
| `/deals/:id/schedule-change` | Refine | [Show pickup, arrival, deadline and response together](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/change-fr-light.png). Preserve decline consequences, informed-only branch, reasons and ability to get help. |
| `/deals/:id/rate` | Keep | Preserve counterparty, accessible stars, optional tags, review visibility, submit and defer. |
| `/deals/:id/dispute` | Refine | [Two required fields and one payout warning](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/problem-fr-light.png). Keep the deadline, evidence timing and refund uncertainty visible. Keep incident reporting separate. |
| `/disputes/:id` | Reshape | [Status, payout hold and evidence](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/dispute-en-light.png) first when open. Promote decision and settlement when closed. Retain notes, attachments and history. |

### Profile, settings and earnings

| Route | Decision | First view and what stays |
|---|---|---|
| `/profile` | Reshape | [Identity first](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/profile-en-light.png). [Prompt only for relevant setup](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/setup-en-light.png). Consolidate duplicate public-profile links. Keep photo notices, email, identity, money, settings, support, legal and sign-out or deletion. |
| `/profile/language` | Keep | Separate device and app choices from account email preference. Retain save feedback. |
| `/profile/notifications` | Refine | [Separate phone permission from account preferences](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/push-fr-light.png). Use two switches and a read-only essential status. Show registration failures and retry when needed. Keep guest and member controls distinct. |
| `/profile/appearance` | Keep | Existing system, dark and light choices are sufficient. |
| `/profile/blocked` | Keep | Keep name and unblock accessible, with empty, loading and failure states. |
| `/profile/delete-account` | Keep | Preserve blockers, consequences, reauthentication, saved-request notices and destructive confirmation. |
| `/profile/public` | Reshape | [Visibility first](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/public-en-light.png) with a compact public card, one editable list of usual routes and a privacy note. Keep [opt-out](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/private-en-light.png) distinct from staff-hidden and disabled states. |
| `/profile/alerts` | Refine | [One row per route](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/alerts-en-light.png), what it watches and remove action. Keep person alerts, limits, add sheet and consent. |
| `/profile/ratings` | Refine | Use one summary, then individual reviews. Keep report status and moderated text. |
| `/profile/payouts` | Reshape | [Per-currency overview](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/earnings-en-dark.png) with expected clearly separate. Show reference, status, amount and date on history rows. |
| `/profile/payout-methods` | Reshape | [Preference and eligible method](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/mobile-ux/screens/payouts-en-light.png). Show one recovery action per blocked method. Preserve legal country, linked destination, pending review and off states. |
| `/profile/payout-methods/dzd` | Refine | Group account, evidence and consent. Keep method-specific identifiers, validation, cheque proof and replacement consequences. |
| `/profile/payout-methods/eur-manual` | Refine | Group bank details, document and confirmation. Preserve country rules, fee notice, Arabic account hint, PDF limits and upload errors. |
| `/payouts/:reference` | Refine | Lead with amount, status and next date. Surface destination review or setup above reference, rate, protection, payment dates and history. |

## Shared surfaces outside the route count

- **Routes.** Use the country picker’s 24 × 16 flag widget next to each endpoint on My parcels, Home, discovery results, journeys and details wherever the country code is known. Use the city alone if the code is missing. Avoid emoji flags and keep place names in the reading order.

- **Shell and guest states.** Keep Home, My parcels, My trips and Messages. Bell and profile stay in the header. Preserve per-tab back stacks, return intents, account boundaries, pending counts, splash recovery and route-not-found exit.
- **Search and matching sheets.** Preserve card preview, choose parcel or trip, signal interest, ask traveler, partial-change review, reset and saved-alert confirmation. A tap on an alert suggestion must not silently subscribe.
- **Editors and evidence.** Preserve local date and time sheets, stop selection, product proof, media replacement, review warnings, upload progress and the focused field above the keyboard.
- **Sensitive actions.** Keep guest payment link management, cancellation, rotation, delay and undo, refusal, no-show, help, evidence and report sheets. Separate reporting a person, a delivery problem and a formal dispute. Keep sign-out and account removal distinct.
- **Shared failures.** Apply compact retry, empty, offline, permission and feature-off patterns everywhere. Preserve server reasons, drafts, localized place names, scroll position and screen-reader announcements.
