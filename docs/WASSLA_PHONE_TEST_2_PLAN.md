# Wassla phone test 2 — findings and implementation plan

24 November 2026. Repository `is-bo/shiptripis`. Investigated `main` at `5cb73b7`. The phone reports concern server release `5ee8cd2`. All incident times below are UTC. Backend references beginning with `apps/`, `config/` or `templates/` are relative to `backend/monolith/`. Mobile references beginning with `features/`, `core/` or `domain/` are relative to `mobile/lib/`.

Investigation and plan: Astra 6.2 (read-only), from a prompt by the lead session, which supplied the live server facts. Committed by the lead on 25 November 2026. The owner's answers to section 2 are recorded in section 6 once given.

The guest payment failure has a reproducible browser explanation. The flight and parcel dates fit. The matching engine rejected the pair because the flight has no pickup stop in Jijel, then the app described that rejection as a date problem. Ticket approval already produces a bell notification and is eligible for push. The server has phone push switched off. DZD payout setup, including the crossed-cheque upload, already exists. Its availability has a separate switch from Stripe Connect.

The six commits after the live release cover VPS health-check retries, Google sign-in build reporting, planner/reviewer rules, Modern Standard Arabic, remaining kilos on trip cards and city labels on cards. P2 and P4 improve what a listing shows. Neither changes which cities a flight serves. The substantive fixes below have not landed on `main`. Existing capabilities identified below were already present in `5ee8cd2`.

## 1. Findings

### 1.1 Guest payment — a privacy setting on the HTML form conflicts with Django's CSRF check

The shared link opens `GET /pay/guest/<token>`. The form posts to the same path and contains `{% csrf_token %}`. Django renders it with the request context. The three logged failures at 21:20:42, 21:22:15 and 21:22:51 reached this HTML route. The Flutter guest screen calls a different JSON checkout endpoint. A browser and an embedded browser can both produce the observed HTML request. The log's `actor_class` records whether Django recognized a user on the request. The payment handler explicitly passes `actor_id=None` in both cases. `config/urls.py:46–54`, `templates/payments/guest.html:36–38`, `apps/finance/guest_web.py:299–325,417–438,486`, `apps/core/middleware.py:40–47`, `apps/finance/urls.py:153–161`, `features/guest/guest_pay_screen.dart:91–101`.

The shared payment shell specifies `no-referrer` so the URL containing the bearer token stays private. In an isolated Chromium 154 test, submitting a same-origin HTTPS form with that exact meta policy sent **`Origin: null` and no `Referer`**. With `strict-origin`, the same test sent the site's origin in both headers. Django 5.1.4 checks a supplied Origin before examining the form token. `null` fails the origin check. If a browser omits Origin entirely on HTTPS, the missing Referer fails the fallback check. A valid hidden token and matching cookie do not rescue either request. The guest-page tests use ordinary `APIClient` submissions and explicitly require the privacy meta tag. `templates/payments/_shell.html:8–10,17–20`, `requirements.txt:1`, `config/settings/base.py:120`, `apps/finance/tests/test_j7c_guest_link_ux.py:346–370,441`. [Django 5.1.4 CSRF middleware](https://github.com/django/django/blob/5.1.4/django/middleware/csrf.py#L434-L469)

The public Caddy sets the forwarded scheme from the TLS connection, and the internal gateway forwards it to Django. Production trusts that header, uses Secure cookies and sets CSRF SameSite to Lax. The supplied trusted origin matches the public HTTPS host. The checked-in VPS cache rule covers static marketing routes. There is no evidence of a cached guest form, an incorrect Secure flag, a missing template tag or a required change to the host allowlist. The exact Django rejection reason, cookie presence and browser used in each historical request were unavailable. The Chromium test establishes a sufficient cause without attributing unobserved headers to the phone. `infra/vps/Caddyfile:22–35`, `infra/vps/gateway.Caddyfile:61–69,84–87`, `config/settings/prod.py:12–25`, `config/settings/base.py:589`.

**Decision for G1.** Preserve `no-referrer`. Make only the token-authorized guest HTML checkout independent of Django's cookie-based CSRF check. Django's default CSRF cookie is separate from the login session. Neither cookie supplies authority here. Possession of the unguessable, expiring, revocable link authorizes starting hosted checkout for one outstanding obligation. The server chooses the amount, validates the rail, binds the attempt to the order and grants no account, deal, chat or refund authority. The provider still requires the payer's action, and only verified payment processing can fund the order. Preserve these properties even when a signed-in member opens another person's link. `docs/SHIPTRIP_V1_SPEC.md:809–823`, `apps/finance/services.py:385–410,1276–1346,3116–3159`, `apps/finance/guest_web.py:373–395,417–456`.

**Classification:** reproducible web bug. The historical subreason remains unverified. There is no reason to trust `Origin: null` globally, widen trusted origins, weaken Secure cookies or change the proxies.

### 1.2 Notification permission — Profile is the only prompt today

Android declares `POST_NOTIFICATIONS`. The native bridge knows whether the Android 13+ runtime permission exists. On iOS, Flutter requests ordinary alert, badge and sound authorization. Firebase starts after the first frame. The app-wide coordinator restores permission, listens for changes and refreshes on resume. The explicit request presently comes from **Profile → Notifications**. That screen already distinguishes a requestable denial, a denial requiring system Settings, missing Firebase configuration and failed device registration. `mobile/android/app/src/main/AndroidManifest.xml:2–3,48–51`, `mobile/android/app/src/main/kotlin/eu/wassla/app/MainActivity.kt:13–25`, `mobile/lib/main.dart:34–55`, `mobile/lib/app/app.dart:37`, `core/push/push_messaging.dart:138–165,268–281`, `core/push/push_coordinator.dart:93–102,127–199`, `features/profile/notification_settings_screen.dart:101–138,169–217`.

This was intentional. V1 says to ask contextually from Profile and never on the first frame. Ismail's latest request changes the prompt's timing. Ask once on the first usable foreground screen, after first paint and messaging initialization, including when the person is still a guest. Sign-in is required later to register the device to an account. An OS denial leaves the app, bell and account notification preferences usable. `docs/SHIPTRIP_V1_SPEC.md:1144–1163`, `docs/PUSH_NOTIFICATIONS_RUNBOOK.md:120–138`, `mobile/test/phase8fd_push_test.dart:256–334`.

**Classification:** requested product change. Permission, Settings recovery and device registration already exist.

### 1.3 Payouts — history, method setup and money movement have different gates

**History.** Profile exposes both Payouts and Payout methods. `GET /api/payouts` returns the signed-in traveler's paginated earnings. `GET /api/payouts/<public UUID>` scopes the detail to the same traveler. History does not require Connect or payout profiles. An account with no earnings should get an empty list and a route to setup. Two real UI defects are visible in source. History fetches only page 1 of 50 and renders that page even if `next` exists. A detail needing setup looks for `configure_payout_method`, but the server supplies rail-specific actions such as `configure_dzd` or `resume_eur_setup`. The intended setup button can therefore disappear. Neither defect establishes what happened on the owner's particular history screen. `features/profile/profile_screen.dart:99–109`, `apps/finance/views.py:617–652`, `mobile/lib/app/app_state.dart:795–812`, `features/profile/payouts_screen.dart:46–88`, `apps/finance/payout_mobile.py:43–57,73–83,324,354–357`, `features/profile/payout_detail_screen.dart:270–278`.

**Methods.** `GET/PATCH /api/payouts/methods` reads the two methods and saves an explicit EUR-only, DZD-only or both preference using revision checks. The profile views require authentication, verified email for writes, and `PAYOUT_PROFILES_ENABLED`. With profiles off, the methods endpoint raises a plain 404. The app offers the page anyway and renders a generic error. An active traveler or dual-role member can write a method. A sender-only account seeing a setup action can reach a server refusal. The lead supplied the keyring state, but **did not supply the running value of `PAYOUT_PROFILES_ENABLED`, the tester's role or the methods response**. The example defaults to false. Verify the deployed value before diagnosing this phone. `apps/finance/payout_profile_api.py:135–151,194–237`, `apps/finance/payout_profiles.py:30–66`, `features/profile/payout_methods_screen.dart:214–242`, `infra/vps/stack.env.example:41–51`, `docs/WASSLA_DISCOVERY_PRO_PLAN.md:1892–1897`.

**EUR.** Hosted Stripe Connect onboarding, dashboard access and readiness refresh exist. With profiles on, Connect off and no countries, the summary returns `eur.supported=false`, no EUR actions and an empty country list. Direct onboarding returns `stripe_connect_unavailable` when the Connect gate is reached. The app still enables EUR-only and Both. On a fresh account those choices open a country dialog whose only action is Cancel. The EUR card describes setup from the method state without using the separate availability field. With Connect enabled, the app opens the server-issued hosted URL and refreshes on return. A browser return alone proves nothing about readiness or a bank payout. `apps/finance/payout_mobile.py:20–58`, `apps/finance/payout_accounts.py:162–199`, `apps/finance/payout_account_api.py:77–93,130–147,160–202`, `features/profile/payout_methods_screen.dart:57–100,104–124,138–195,307–330,420–434`.

**DZD.** The implemented manual method is the traveler's Algerian postal account. It takes first name, last name, CCP number, two-digit CCP key, 20-digit RIP and **a photo of the full crossed cheque**. The app uploads a multipart image to `POST /api/payouts/proofs`, then submits its reference and the profile revision to `POST /api/payouts/profiles/dzd`. The backend validates the image, ownership and purpose, encrypts the evidence and account fields, exposes masks and sends the profile for review. The review requires a legal-name check against approved ID. The traveler's cheque and Finance's later transfer receipt are separate documents. Neither generic bank RIB entry nor an optional-document route is implemented. V1 requires capability-based EUR and manual fallback. The finance contract supplies the concrete CCP/RIP workflow. `docs/SHIPTRIP_V1_SPEC.md:825–831,837–854`, `docs/PHASE8F_H6A_MOBILE_PAYOUT_CONTRACT.md:102–118`, `apps/finance/payout_profile_api.py:58–78,247–263`, `apps/finance/payout_evidence.py:19–41,46–94`, `apps/finance/payout_profiles.py:175–241`, `mobile/lib/data/repositories.dart:1640–1683`, `docs/ADMIN_OPERATIONS.md:358–371`.

There is a second setup trap. The DZD card sends a new traveler directly to the upload form. Submitting a document creates a reviewed-version candidate but does not enable the currency preference. A new method defaults to disabled, and the summary projects it as `inactive` even after submission. That distinction is valid for money routing. The app needs to explain it and offer the explicit preference choice. It must not silently move a traveler from EUR to DZD or from EUR-only to Both. The form also reads the latest revision *after* uploading, which can defeat the user's protection against replacing something changed since they opened the form. `features/profile/payout_methods_screen.dart:625–660`, `features/profile/dzd_setup_screen.dart:144–179`, `apps/finance/models.py:1031`, `apps/finance/payout_profiles.py:49–66,229–252`, `apps/finance/payout_mobile.py:61–97`.

**Money boundary.** Incoming Stripe and Chargily test payments and the configured rate of 280 DZD/EUR do not enable outgoing payouts. Preferences apply to future funding. With both methods enabled the server selects the eligible currency by funding rail. Turning profiles on also changes deal-balance funding preflight. Preserve integer EUR cents, the server's frozen FX and destination, the funded arrival floor, 48-hour protection and dispute freeze. `apps/finance/payout_snapshots.py:62–103`, `docs/WASSLA_DISCOVERY_PRO_SPEC.md:85–93`, `docs/PHASE8F_H6A_MOBILE_PAYOUT_CONTRACT.md:33–54`.

**Classification:** Connect onboarding is switched off. Profile and private-store activation are unverified operations prerequisites. The dead choices, lost setup action, first-page-only history and unclear DZD preference flow are code defects. General bank/RIB support would be new money scope.

### 1.4 Route alerts — offering an alert and delivering an alert are separate user actions

**Offering one.** A signed-in member can manage alerts in Profile, choose trips or requests and two places, or follow a person's usual route. Browse already keeps canonical filters. When a filtered search is empty it offers to clear them. It does not offer to watch those cities. `features/profile/profile_screen.dart:117–127`, `features/discovery/alerts_screen.dart:93–100,203–252`, `features/discovery/person_screen.dart:257–303`, `features/discovery/browse_screens.dart:252–269,367–390`.

**Delivering one.** Posting an open request, opening it after the deposit, or publishing a journey schedules durable fan-out. The worker re-reads policy and listability, compares ordered served localities, honors person visibility and blocks, excludes the owner, and claims a six-hour quiet period per alert. Creation deduplicates active alerts and caps them at ten per member. A hit publishes `discovery.route_alert` to the member's bell and is eligible for marketplace push. A push or bell tap opens the relevant listing. An alert watches publication on a route. It does not promise the parcel passes all compatibility gates. `apps/parcels/views.py:536`, `apps/finance/services.py:904`, `apps/trips/services.py:290`, `apps/discovery/alerts.py:41–58,73–169,180–254`, `apps/discovery/models.py:21`, `apps/notifications/push.py:455,672–679`, `core/push/push_coordinator.dart:435,515–529`, `features/notifications/notifications_screen.dart:201–210`.

There is also an automatic **trip-fit alert** when a request opens. It uses the existing compatible-journeys ranking, picks a traveler's best qualifying trip and applies policy caps, normally 30 travelers per request and five per traveler per 24 hours. A traveler already told about the request is excluded from the route-alert fan-out for it. Marketplace preference controls eligible phone delivery. A bell row and a phone banner are independently observable. `apps/discovery/trip_fit.py:45–68,82–115`, `apps/discovery/alerts.py:91–119`, `docs/WASSLA_DISCOVERY_PRO_SPEC.md:161–173,460–474`.

**Classification:** a contextual invitation is missing UX. Notification on a qualifying new listing already exists. Live FCM is off, and the supplied facts do not identify a particular saved alert, qualifying new event or failed fan-out. Recommended default is one explicit offer after an empty two-city search, with the existing delivery system behind it.

### 1.5 Approved flight ticket — the bell event exists independently of Firebase

The staff review service locks the pending proof, treats a replay as a replay, records the decision, queues the traveler's email and publishes `leg_proof.status_changed` with the journey, mode, status and outcome to the traveler. The targeted publish writes `Notification` in the business transaction, schedules durable dispatch and tries transport after commit. The matrix makes ticket approval an **essential** event on Android channel `account` and selects localized flight-approval copy. The app's bell recognizes the event and opens the journey. It labels the row only “Verification update,” which makes an approval easy to overlook. `apps/admin_panel/services.py:516–578`, `apps/core/redis_bus.py:90–115`, `apps/notifications/transport.py:19–35`, `apps/notifications/push.py:239–249,547–566,734–749`, `domain/notification.dart:73,302`, `features/notifications/notifications_screen.dart:256,392–395`, `mobile/lib/l10n/app_en.arb:1875`.

`FCM_ENABLED=false` is sufficient to explain **no Firebase phone banner**. Django returns before enqueueing FCM work and the Go FCM consumer is disabled. It cannot explain an absent database row. Even when FCM is on, delivery needs an active device for the right traveler, OS permission, a usable Account channel and a working consumer. A WebSocket delivery receipt for that user suppresses fallback push. Foreground handling refreshes the app without a second banner. `apps/notifications/push.py:697–726`, `backend/services/cmd/notification/main.go:184–215`, `backend/services/internal/notification/fcm.go:410`, `core/push/push_messaging.dart:95–103`, `docs/PUSH_NOTIFICATIONS_RUNBOOK.md:6–21`.

The release workflow passes the four Android Firebase identifiers. `GOOGLE_SERVER_CLIENT_ID` serves Google sign-in. Authenticated token registration, per-installation identity, rotation and logout handling already exist. Android creates Messages, Deliveries, Account and Payments channels. Build variables prove neither successful registration on this phone nor physical delivery. No device receipt, historical bell row, active channel state or controlled send result was supplied. `.github/workflows/android-release.yml:115–136`, `core/push/push_coordinator.dart:295–369`, `mobile/lib/data/repositories.dart:2022–2035`, `mobile/lib/data/auth_repository.dart:172`, `apps/accounts/views.py:111–118`, `apps/notifications/push.py:583–645`, `mobile/android/app/src/main/kotlin/eu/wassla/app/MainActivity.kt:28–46`.

**Classification:** push activation and device verification are operations work. The indistinct bell title is a mobile UX defect. A second approval publisher, registration API or Android channel would duplicate working code.

### 1.6 Partial match — Algiers to Paris covers the flight, leaving Jijel to Algiers uncovered

V1 requires exact equality of canonical matching localities. A locality represents itself. An airport uses its active primary **served** locality. A preferred meeting point is within the selected locality. Preferred pins, a short distance or a plausible road connection cannot substitute for visiting it. The addendum permits a parcel to join at a pickup-enabled stop and leave at a later drop-off-enabled stop. “Covered legs” are the traveler's actual legs between those stops. Even the existing `excellent`, `good` and `compatible` labels all describe pairs that passed the full engine. `docs/SHIPTRIP_V1_SPEC.md:169–205,470–478,549–580`, `docs/WASSLA_DISCOVERY_PRO_SPEC.md:183–193`, `apps/matching/find_travelers.py:146–179`.

The reviewed catalogue maps ALG to Algiers and CDG to Paris. Their physical municipalities are separate catalogue relationships. Journey 11 therefore has matching nodes `[Algiers, Paris]`. Request 1 asks for `[Jijel, Paris]`. The Paris endpoint is served. The flight supplies no pickup at Jijel and establishes no first-mile journey. There is no active feature assigning that segment to the sender, the traveler or a courier. The unset route provider returns `UnavailableRouteProvider`. Straight-line fallback is irrelevant to this canonical flight. `tools/geography/airport_locality_mappings_2026.json:2–55`, `apps/matching/compatibility.py:144–167,423–441,476–493,827–835`, `apps/routing/providers.py:376–382`.

**What the owner sees.** Home matches and Find Travelers omit the pair. Either listing can still appear in ordinary Browse to another eligible viewer. Choosing the request against the trip in focused discovery explains the refusal. On the traveler's side “I can carry this” returns `409 incompatible_candidate`, records no interest and sends nothing to the sender. Today's app gives the misleading date explanation in 1.7. An actual published journey with a qualifying Jijel → Algiers leg followed by the approved flight could cover both endpoints. It must still pass the other gates. `apps/matching/discovery.py:649–658,784–793`, `apps/discovery/matches.py:48–75`, `apps/discovery/interest.py:35–42,55–82,96–106`, `features/requests/discovery_screen.dart:365–417`, `features/discovery/discovery_actions.dart:150–167`.

**Classification:** correct rejection as a full match. A visibly labelled alternative departure is missing product scope. The minimal extension is a browse-only option for a sender willing to reach a different departure city. It must never make the existing Jijel request actionable against the Algiers flight. See Q3 and M3.

### 1.7 Dates — `pickup_before_delivery` is a route-position test

The following trace uses the lead's evaluation at the time of the phone test. Re-running it after departure or expiry would introduce unrelated failures.

| Step | Result for request 1 and journey 11 |
| --- | --- |
| Select the evaluator branch | Request schema 3 and journey schema 2 select canonical matching. The one leg at position 0 is a valid sequence. |
| Check geography completeness | Both request places resolve. Both flight endpoints resolve. This check establishes that catalogue data exists. It does not establish that the journey visits both request cities. |
| Find route positions | `_canonical_candidate_anchors(Jijel, legs)` returns `[]`. The Paris lookup returns the destination at node `1`. Leg position `0` and destination node `1` are correct for a one-leg journey. |
| Select pickup before drop-off | There are zero ordered pairs. The evaluator calls `check("pickup_before_delivery", False)` with no keyword details, then returns its empty result. This explains the exact code and `{}` seen live. The same branch also masks missing delivery, both missing, and genuinely reversed stops. |
| Check time | Execution never reaches the time checks. If the agreed pickup were Algiers, the 26 Nov 21:37 departure falls inside 24 Nov 21:18–30 Nov 21:18, and the 27 Nov 21:37 arrival precedes the 30 Nov 21:18 deadline. Those facts alone establish no permission to collect in Jijel. |

Code path: `apps/matching/compatibility.py:496–506,531–549,692–705,720–742,780–809,827–868,1171–1198`. The app groups `pickup_before_delivery` with `pickup_within_ready_window` and `route_time_order_feasible`, all mapped to “The dates don't line up.” Focused Find Travelers and “I can carry this” share the formatter. `features/discovery/discovery_actions.dart:50–85,150–167`, `features/requests/discovery_screen.dart:482–495`, `mobile/lib/l10n/app_en.arb:2487`.

**Classification:** the compatibility verdict is correct. The server conflates different route failures and the client classifies a route code as a time failure. Fix both. No date arithmetic, timezone, airport mapping, tolerance or Boost change is warranted.

## 2. Questions for Ismail

| ID | Question and recommended default | What waits |
| --- | --- | --- |
| Q1 · Money | **May the lead enable payout-method setup on the test server, including a France-only Stripe onboarding rehearsal once the Stripe platform is ready?** Recommend yes, in two stages. First test the existing CCP/RIP and crossed-cheque process. Then test EUR onboarding with a traveler who genuinely qualifies for a French payout account. Keep actual payout execution off. Enabling profiles can require a traveler preference before a sender funds a deal. | Operations O4 and O5. The UI fixes can proceed without changing a live switch. |
| Q2 · Money scope | **Do you also want a regular Algerian bank account with a RIB, in addition to the postal account?** Recommend keeping CCP/RIP and the required full crossed cheque for this release. Another bank rail or another accepted document needs its own decision about what Finance verifies and how it pays. | Only a new bank rail or evidence rule. Neither is included in these packages. |
| Q3 · Matching and first mile | **If the flight starts in Algiers, should we show it to the sender under “Other departures to Paris,” with “You would need to bring the parcel to Algiers”?** Recommend yes, as an optional browse result. The sender arranges and pays for Jijel → Algiers. Wassla promises transport only from the agreed pickup. The original request keeps its pickup. A sender who wants to post from Algiers makes that choice explicitly through the existing posting flow, with its normal deposit terms. | M3 and the corresponding addendum wording. Automatic pickup changes, moving an existing deposit or paying someone for the first mile need separate money and matching decisions. |
| Q4 · Alerts | **Where should Wassla first offer to watch a route — after an empty search, after posting, or both?** Recommend the empty search when both cities are known. Offer “Tell me when a trip is posted” or the equivalent for requests. Create the alert only on confirmation. Existing alert hits and automatic trip-fit notices continue under their current rules. | A1 placement. Testing existing alert delivery can start now. |

The first-open permission request is already an owner decision. Keep the existing denial recovery. No owner decision is needed to correct the date explanation, identify an approved flight in the bell or remove an impossible payout control. Deployment and each change to a running service still require explicit approval.

## 3. Operations for the lead — no code

1. **O1 · Establish the phone and server baseline.** Record server SHA, Android build SHA/version, tester role and verified-email status, without collecting a token or bank data. Read effective non-secret booleans for payout profiles, DZD execution, Connect and FCM. For the tester's owner-scoped requests, distinguish `GET /api/payouts` returning an empty 200 from a history error, and `GET /api/payouts/methods` returning 404 from a 200 with EUR disabled. For the ticket, find the approval audit and the traveler's `leg_proof.status_changed` row, then check the same user's bell, including the all/history read if needed. If the row is absent, trace the staff entry point and transaction before changing FCM. Record only safe statuses and event identifiers. `apps/notifications/views.py:32–58`, `apps/finance/views.py:617–652`.

2. **O2 · Confirm guest checkout after G1.** If a sanitized Django CSRF reason from one of the three timestamps already exists, record the reason category only. Do not copy a raw path, Referer, cookie, email or token into a ticket. After the approved deployment, open a fresh, synthetic test obligation through public HTTPS in Android Chrome and an embedded browser if available. Also open it with an existing Wassla login. Check guest payment scope, hosted checkout, return and verified test webhook. Use the guest-supported Stripe rail. Chargily test checkout being on does not make it a guest rail. `apps/finance/providers/stripe.py:141`, `apps/finance/providers/chargily.py:121`.

3. **O3 · Enable and prove push, with Ismail's OK.** This can use the current Profile permission action before N1 ships. On the actual release build, check the Firebase app and sender identifiers against project `waa-eefab` and package `eu.wassla.app`. Grant notification permission, enable the Account channel, sign in as the test traveler and verify a successful authenticated device registration and an active installation for that user. Check the privately mounted Admin credential belongs to the same project, FCM sending is authorized, the stream/groups are configured and the reviewed build has green CI. Then set `FCM_ENABLED=true` in the VPS configuration and recreate the affected processes through the release procedure. Verify the Go consumer heartbeat, Redis lag and results processing. Approve a **new** synthetic pending ticket while the signed-in phone is backgrounded with no other foreground session receiving that user's event. Record the bell row, dispatch, FCM stream consumption, provider acceptance, physical notification and tap into the correct journey. Repeat in foreground for one bell update and no duplicate banner. Do not replay the owner's past review. On failure, isolate the first missing stage. Rollback is the existing FCM switch. For iOS, verify the iOS Firebase app ID, signing profile, Push Notifications capability, APNs key and a physical iPhone separately. `docs/PUSH_NOTIFICATIONS_RUNBOOK.md:120–159,179–206`, `infra/vps/README.md:130–159`.

4. **O4 · Rehearse DZD setup after Q1.** Verify test mode, the existing active key and historical keyring, fingerprint key, and the private payout S3 store, permissions and read/write health. The keyring alone proves no upload capability. Before enabling `PAYOUT_PROFILES_ENABLED`, check the effect on new deal-balance funding with a synthetic traveler both with and without a preference. Keep payout execution separate. Use a verified-email test traveler, explicit DZD preference, synthetic CCP/RIP details and a synthetic full cheque. Verify upload, masked pending state, identity attestation by authorized staff, audited review and approved state. Check that a funded payout retains its bound destination and FX. No outgoing transfer is needed for this rehearsal. `infra/vps/ENVIRONMENT.md:81,97–99,147–148`, `apps/finance/payout_snapshots.py:73–103`, `docs/ADMIN_OPERATIONS.md:358–371`.

5. **O5 · Rehearse EUR onboarding after O4 and Q1.** Follow the provider runbook. Complete the Stripe **test** Connect platform profile and hosted bank collection. Verify the platform account ID and mode-matched credential, pinned API version, and distinct connected-accounts webhook signing secret. Register the connected-accounts endpoint `/api/payments/webhooks/stripe-connect` with the runbook events. The HTTPS onboarding return and refresh URLs must use the public origin and the existing `/payouts/stripe/return` and `/payouts/stripe/refresh` paths. Validate configuration with the allowlist empty, then enable onboarding and test FR only. Prove hosted setup, expired-link recovery, server readiness refresh, webhook redelivery and dashboard access. A DZ legal account gets the DZD alternative. Keep `STRIPE_CONNECT_PAYOUTS_ENABLED=false` and `STRIPE_CONNECT_NON_STRIPE_FUNDING_ENABLED=false`. Do not enable live mode, DE/ES or automatic execution as part of this task. Roll back onboarding with `STRIPE_CONNECT_ENABLED=false` while retaining webhook reconciliation. `docs/PROVIDER_ACTIVATION_RUNBOOK.md:67–137`, `config/settings/connect.py:20,89–176`, `config/urls.py:55–69`.

6. **O6 · Confirm both alert paths.** Use two different test accounts, an explicitly saved two-city alert and a newly published eligible item in the right direction. Verify the durable job, single bell entry and correct listing on tap. Background phone receipt additionally depends on O3, OS permission and marketplace push preferences. Separately open a genuinely compatible request for an existing trip and verify the trip-fit notice takes precedence for that traveler. Request 1 and journey 11 are a negative fixture for trip-fit delivery.

## 4. Package rules and gates

Use `CLAUDE.md:30–55,56–90` and discovery plan §§1.4–1.8. This plan comes from a read-only Astra 6.2 investigation, used in place of the Opus extra-high planner by the owner's instruction for this plan only. The lead owns coordination, gate and merge. Ismail runs **Astra 6.2** for the independent read-only pass of every package, using a self-contained prompt from the lead. The lead verifies findings against source and returns fixes to the original builder.

One branch from current `main`, one package per PR into `main`. Each PR records evidence for every **Done when** line, its phase document, dated implementation-status entry and board handoff. Merge only with all CI green, including **Schema drift**. Serialize the shared status and board edits at integration. Each package removes the behavior, copy and tests it supersedes. Rewrite a test of a superseded rule with an explanation in the PR. Never weaken a safety assertion.

The following check names refer to the full plan §1.4 suites:

| Check | Commands |
| --- | --- |
| **Django** | In `backend/monolith`: `ruff check .`, `python manage.py makemigrations --check --dry-run`, `python -m pytest -q --ds=config.settings.dev` against PostgreSQL. |
| **Contracts** | For a migration, regenerate and commit the SQL/sqlc contract, then run `task check-drift` in `backend/`. These packages anticipate no migrations. |
| **Go** | If Go changes or a Redis channel is added or renamed, in `backend/services` run `gofmt -l .`, `go build ./...`, `go vet ./...`, `go test -race -count=1 ./...`. No new notification channel is planned. |
| **Mobile** | In `mobile`: `flutter gen-l10n`, `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --fatal-infos`, `flutter test`. Run the platform build/config checks for any changed native surface. |

Every changed screen gets **English and Arabic screenshots at 360 px**, including RTL, relevant loading/empty/error states, and keyboard open for forms. Save named PNGs under `docs/screenshots/<package id>/` and list them in the phase document. Every user-facing string, including errors and accessibility labels, exists in English, French and Modern Standard Arabic. Keep the bell in the header. Preserve funded-only location disclosure and public payload allowlists. Any new product switch belongs to server marketplace policy and is read at action time. Existing infrastructure kill switches keep their existing owners. No professional transporter, courier handoff, manifest or custody work is in scope.

### G1 · Guest checkout without a browser-session dependency

**Builder:** Claude Opus, extra-high. **Checks:** Django. **Order:** independent of #64/P3A, P3C and P3B. No shared product files with those packages. G1 and F1 both exercise Finance, so rerun the integrated finance suite after both merge.

**Goal and files.** In `apps/finance/guest_web.py` narrowly exempt `guest_payment_page` from session/browser CSRF and remove its unused `{% csrf_token %}` from `templates/payments/guest.html`. Preserve the shared shell's `no-referrer`. Apply HTTP `Referrer-Policy: no-referrer` and private `no-store` to all guest responses, including redirects and errors. Keep GET side-effect free, throttling, the uniform invalid-link response and the existing already-paid case. The action always resolves authority from the path token. Recheck guest-link validity and order binding at checkout under the same order-first lock used for revocation in `apps/finance/services.py:1300–1321,3134–3192`. Preserve provider idempotency and retry behavior. Keep authenticated finance, staff forms, other guest pages and global middleware untouched.

**Tests and second pass.** Extend `apps/finance/tests/test_j7c_guest_link_ux.py` and the existing guest payment tests with CSRF enforcement enabled. Cover a fresh cookie-less payer, a signed-in unrelated member, null Origin, absent Origin/Referer, expired/revoked/consumed/wrong-order cases, receipt validation, duplicate taps, revocation versus checkout and provider failure. Check unchanged CSRF enforcement on a session-authorized form, forbidden guest fields, redirect headers and webhook-only settlement. The independent pass verifies that a session never adds authority, the lock and replay tests have real assertions, and a failed or repeated attempt cannot fund twice. Capture the guest page, validation and completion states in both screenshot languages.

**Done when**

- A fresh valid guest link reaches hosted test checkout through the public HTTPS flow even with cookies unavailable.
- A stale or invalid capability cannot start a payment. Amount, actor and order remain server-owned, and sensitive link data stays out of references, logs and outbound navigation.

### N1 · Ask once on first open and recover from denial

**Builder:** Claude Sonnet, high. **Checks:** Mobile and platform config/build checks. **Order:** independent of P3A and P3C. Can be prepared alongside P3B, with ARBs and generated localizations integrated in sequence. Keep the entry point in the app-wide coordinator, outside P3B's Profile screen.

**Goal and files.** Use `mobile/lib/main.dart`, `core/push/push_coordinator.dart`, `core/push/push_messaging.dart`, `core/session/token_store.dart` and `features/profile/notification_settings_screen.dart`. After first paint, messaging readiness and foreground resume, request once per installation when the OS can ask. Coordinate startup, resume and the Profile button so they cannot start two prompts. Persist the automatic-attempt marker independently of account or logout. Android 13+ can report a requestable denial before the first request. Use installation history and actual OS status together. Older Android gets no runtime dialog. iOS asks when undetermined, respects authorized/provisional status and offers Settings after denial. Missing configuration or failed initialization must not block launch or consume the first eligible prompt. Register only after grant and sign-in. Update `docs/SHIPTRIP_V1_SPEC.md:1155` and `docs/PUSH_NOTIFICATIONS_RUNBOOK.md:120–138` to record Ismail's timing decision.

**Tests and second pass.** Replace the contextual-only expectation in `mobile/test/phase8fd_push_test.dart:256` and extend `mobile/test/k5_cold_start_test.dart`. Cover guest-first then login, restart, double resume, permanent and requestable denial, prior grant, settings return, Android below 33, unavailable Firebase and registration retry. Verify no first-frame delay and no automatic re-prompt after dismissal or denial. Capture first-open and Profile granted/denied/Settings states plus a real Android 13+ prompt. Identify the system-owned dialog separately from Wassla's translated UI.

**Done when**

- A fresh configured phone asks once at first usable open without requiring sign-in or a visit to Profile.
- Declining leaves the app usable. Profile gives the appropriate retry or system Settings action, and granting later reconciles registration for the correct account.

### N2 · Identify the ticket decision in the bell

**Builder:** Claude Sonnet, medium. **Checks:** Mobile. **Order:** no server or photo-package dependency. Integrate after N1 if they share ARBs. No change to staff decisions or transport.

**Goal and files.** Use the existing `AppNotification` payload in `domain/notification.dart` and `features/notifications/notifications_screen.dart`. For `leg_proof.status_changed`, render the flight/ferry and safe decision from the server, including a distinct request for more information. Use the existing neutral label when fields are absent or unknown. Keep the existing journey destination and server authorization. Maintain the three ARBs.

**Tests and second pass.** Test an approved flight, rejection, request for more information, fallback and tap destination using real-shaped notification payloads. Verify a stored rejection status with a request-for-more outcome reads correctly, and no evidence, private reason or document identifier appears. Capture the bell at 360 px in English and Arabic.

**Done when**

- The traveler can recognize “Flight ticket approved” in the bell with FCM on or off. One review still produces one inbox event.
- The transport portion is accepted separately on O3 evidence from a physical phone. No additional publisher is introduced.

### F1 · Make payout setup availability and actions explicit on the server

**Builder:** Claude Opus, extra-high. **Checks:** Django. **Order:** independent of P3C/P3B. #64 (merged) also touched Finance models/jobs and shared storage; consume their interfaces and leave those files alone.

**Goal and files.** In `apps/finance/payout_profile_api.py`, `payout_account_api.py` and `payout_mobile.py`, expose a stable authenticated profiles-disabled outcome and distinguish Connect disabled, no enabled account country, unsupported declared country, email/role restriction and provider outage. Derive usable actions from the same existing gates that enforce writes. Reuse existing stable codes where available. Preserve the distinction between an account's stored preference/readiness and whether a new setup can be started now. For history/detail, publish setup actions only when the traveler can use them. Preserve owner-scoped history when profiles are off. Keep funding selection, profile revision/consent rules, bank review and provider execution in their existing services. No new rail or switch.

**Tests and second pass.** Extend `apps/finance/tests/test_phase8fh6a_mobile.py`. Exercise profiles off/on independently of Connect, empty allowlist, legitimate FR/DZ declarations, sender-only and unverified accounts, direct POSTs, EUR disabled while DZD setup works, existing preferences after a switch change, stale revisions and another user's UUID. Verify private fields are write-only and no action or status claims payout execution. The independent pass checks ownership, action/read-versus-write consistency, concurrent preference updates, idempotency, funded snapshots and unchanged amounts.

**Done when**

- An authenticated client can distinguish unavailable setup from an empty history and a temporary failure. Every offered financial setup action agrees with server enforcement.
- DZD setup can operate with Connect off. Reading or changing availability creates no account, transfer, new preference or modification to a funded instruction.

### F2 · Make payout history and method setup usable on the phone

F2 starts after C1. Read the order-scoped rail list and payment options reason from the server.
An empty list has no payable rail. Refresh after a refused tap and resume through checkout.
Use the order's guest-capable rails and the link's `can_create` to offer sharing. Render the
server's settlement amount and rate without client conversion.

**Builder:** Claude Opus, high. **Checks:** Mobile. **Depends on:** F1 merged. **Photo order:** land after P3B for `features/profile/profile_screen.dart`, shared app state/repository edits and localization. P3C has no direct dependency.

**Goal and files.** Update `features/profile/{profile_screen,payouts_screen,payout_detail_screen,payout_methods_screen,dzd_setup_screen}.dart`, `domain/payout.dart`, `mobile/lib/app/app_state.dart`, `mobile/lib/data/repositories.dart` and ARBs as needed. Show setup-off, verified-email and role guidance from the server. Disable impossible new preference choices with an explanation and keep saved choices visible. Never open an empty country dialog. Use the actual rail actions to open setup from detail. Load subsequent owner-scoped history pages without duplicate rows. Use the existing hosted EUR links and server refresh. For DZD, clearly separate submitting a document for review from selecting DZD for future payments. Offer explicit currency consent and preserve any EUR choice. Bind edits to the revision the user saw and handle conflicts by refreshing before another submission. Keep the six approved inputs and the crossed-cheque wording.

**Tests and second pass.** Extend `mobile/test/phase8fh6b_payout_screens_test.dart` using F1 response shapes. Test history empty, retry, page 2 and account change, detail setup action, profiles off, Connect off/empty countries, EUR return without readiness, DZD from a fresh or EUR-only account, failed upload, concurrent revision change, pending review and masked approved state. Exercise a real camera/gallery upload on the test server in O4. Verify every success screen follows a server response and no client arithmetic changes settlement. Screens include history, methods, legal-country selection and DZD form with keyboard, plus unavailable and review states.

**Done when**

- A traveler understands which method can be set up, why EUR can be unavailable and how to submit and explicitly choose DZD. The app cannot claim that submitting a cheque paid anyone.
- History remains readable independently of setup, later pages are reachable, and an actionable detail opens the correct setup path without exposing bank data.

### M1 · Give missing route stops their own rejection reasons

**Builder:** Claude Opus, extra-high. **Checks:** Django. **Order:** the narrow evaluator change can run alongside P3C and P3B. #64 has merged; rebase on the tip of `main` before the final matching gate because its discovery and matching projections consume this evaluator. Avoid its serializers and `find_travelers.py`.

**Goal and files.** In `apps/matching/compatibility.py`, distinguish an unresolved catalogue, absent pickup stop, absent drop-off stop, both absent, and both present without an ordered pair. Use stable reason codes for missing stops. Reserve `pickup_before_delivery` for an actual order failure. Preserve alternate-pair selection for repeated stops, the existing legacy route-anchor semantics and all hard gates. Return the reasons through the existing allowlisted `apps/matching/public_contract.py` projection. Internal details may identify which end failed. Public output needs no raw anchors, pins or distances. Update the matching explanation in `apps/admin_helper/skill/knowledge/trips-and-matching.md:156` and regenerate its existing instructions.

**Tests and second pass.** Extend `apps/matching/tests/test_phase8c_canonical.py`, `test_phase_j7b_route_matching.py` and `apps/discovery/tests/test_interest.py`. Freeze the incident clock. Test Jijel/Paris against ALG/CDG, both missing, delivery missing, reverse order, repeated stops, an unresolved airport, Algiers/Paris on the same dates, genuine pickup-window and deadline failures, and a real two-leg Jijel–Algiers–Paris journey. Compare compatibility, price inputs and covered legs before/after on accepted fixtures. Verify direct interest and offers remain refused for the original pair, including with Boost. Independent pass checks evaluation order, public reason projection and unchanged eligibility/financial results. Record any rewritten old reason-code assertions.

**Done when**

- Request 1's equivalent returns `compatible=false` with a missing-pickup reason. Its rejection makes no assertion about dates.
- A genuine wrong order, bad pickup window and missed deadline remain distinct. Every previously valid route retains its real covered legs and all downstream checks.

### M2 · Explain route and date failures consistently on the phone

**Builder:** Claude Opus, high. **Checks:** Mobile. **Depends on:** M1 merged. **Photo order:** after P3B. `features/discovery/discovery_actions.dart` and discovery presentation are adjacent to its card work. P3C has no direct overlap.

**Goal and files.** In `features/discovery/discovery_actions.dart`, `features/requests/discovery_screen.dart` and the ARBs, map the M1 reasons to distinct actionable copy. For this case use “This trip does not pick up in the parcel's departure city.” Use city names only where the screen already has permitted city data. For the older server's ambiguous `pickup_before_delivery`, use wording true of both releases, such as “The trip must visit the pickup city and then the delivery city.” Keep actual time and deadline explanations separate. Use the same formatter on both entry paths.

**Tests and second pass.** Extend `mobile/test/phase_j7b_route_matching_test.dart` and discovery widget coverage. Feed the actual old and new 409 shapes through both “I can carry this” and focused Find Travelers. Cover deduplication, unknown codes and right-to-left text. Capture both rejection screens. Verify that rendering a reason never enables a signal or proposal.

**Done when**

- The owner sees a pickup-city explanation for this pair on both paths, including during a staggered app/server rollout.
- Only a genuine temporal rejection gets date copy. The refusal still comes from the server.

### A1 · Offer to watch an empty route search

**Builder:** Claude Sonnet, high. **Checks:** Mobile. **Depends on:** Q4 for placement. **Photo order:** after P3B's discovery widgets. P3C is independent.

**Goal and files.** In `features/discovery/browse_screens.dart` and `features/discovery/alerts_screen.dart`, reuse the existing add-alert sheet and repository action. For an enabled, successfully loaded empty search with two distinct canonical cities, prefill the places, direction and Trips/Requests choice. Explain that the alert watches new listings between those cities. A date filter is not part of the saved alert. Confirm before creating it. Handle an existing alert, sign-in, disabled listings, offline/error and the ten-alert cap. Keep the existing clear-filter action and Profile management. Add no background subscription or server fan-out.

**Tests and second pass.** Extend `mobile/test/l2b_browse_test.dart` and `l2b_person_profile_alerts_test.dart`. Verify the right watch type, normalized place IDs, no writes on display/dismiss, exactly one confirmed creation, retry/deduplication and no offer for incomplete filters, disabled listings or failed searches. Capture empty search, confirmation and saved state. Verify both alert deep links with O6.

**Done when**

- A member with an empty two-city search can save the intended alert without retyping the cities and can later turn it off.
- A qualifying future listing uses the existing bell/marketplace push path. No duplicate trip-fit delivery or silent subscription is introduced.

### M3 · Show other departure cities without making a partial journey bookable

**Builder:** Claude Opus, high. **Checks:** Mobile for the recommended browse-only implementation. Any approved server contract change is a separate Opus/Django package before its client. **Depends on:** Q3, M1 and M2. **Photo order:** after P3B. Land after A1 because both touch Browse. P3C is independent.

**Goal and files.** From an empty sender Find Travelers result, offer the explicit action “See other departures to Paris.” Reuse the destination-filtered public trip listing. It already supports a canonical destination without an origin. Let the sender narrow to a departure they can reach, such as Algiers. Label the section **Other departures** and show the actual published cities. Keep these rows out of Matches, compatible counts, ranking, trip-fit alerts and “I can carry this.” A browse listing establishes a route only. For the single-flight example, explain who brings the parcel to Algiers. For a multi-stop result, only name a pickup/drop-off pair the listing actually establishes. Do not infer a road itinerary or present an untested date/capacity promise. `apps/discovery/views.py:214–244`, `apps/discovery/listings.py:99–127`, `features/discovery/browse_screens.dart:37–77`, `features/requests/discovery_screen.dart:365–417`, `features/discovery/discovery_actions.dart:198–220`.

Use the existing canonical picker, trip preview and explicit posting flow. When the selected handoff is an intermediate stop, do not blindly prefill the trip's first and last stops. Keep the information-only result if an exact prefill is unavailable. The original posted request is never edited, duplicated, charged or cancelled by browsing. A new posting follows its own disclosed deposit and pricing, and only a server-compatible request can lead to a sender proposal. Record the approved wording and responsibility in `docs/WASSLA_DISCOVERY_PRO_SPEC.md`. A request to transact against the original request with an alternate pickup returns to Ismail for a separate design covering consent, price, deposit and funding.

**Tests and second pass.** Use the Jijel/Algiers/Paris fixture in Browse and Find Travelers tests. Verify the ALG flight appears in other departures while the exact match count stays zero, multi-stop labels are truthful, full matches stay distinct, and return/back creates no request, interest, reservation or payment. Verify a public card has no exact pin, address, tracking number or detour distance. Capture the empty match result, alternative listing and first-mile explanation. The independent pass checks privacy, sender-first proposal authority, Boost and the boundary between browsing and paid posting.

**Done when**

- The sender can find the Algiers flight and understand exactly which part of Jijel → Paris remains their responsibility.
- Every action on the original pair still uses the full server evaluator. No package assigns a courier, moves a deposit or reveals a private meeting point.

## 5. Order and release evidence

1. **Start with O1 and the owner questions.** Run G1 first in the payment lane. Prepare N1/N2 in the phone lane and M1 in the matching lane. F1 can proceed independently in the finance lane. These are file-isolated lanes for scheduling. Under the repository's one-package-at-a-time rule the lead hands off and merges serially unless Ismail authorizes concurrent builders.
2. **Photo packages first.** P3C (chat server lane) and P3B (app) finish before this plan's packages start, by the owner's instruction of 25 November 2026. P3B's Profile, discovery, avatar and chat surfaces land before F2, M2, A1 or M3 touch adjacent UI. If the photo builders expand their file lists, the lead rechecks overlap before handoff.
3. **Land server contracts before consumers.** F1 → F2 and M1 → M2. N1 → N2 is the simplest localization merge order. A1 follows the alert decision. M3 follows A1, M2 and the first-mile decision. Shared ARBs, generated localizations, specs and status files are rebased and regenerated from the merged tip.
4. **Activate by capability.** G1 → approved release → O2. O3 can start with Profile on the existing build. O4 → O5 requires the separate money approval. O6 can prove bell delivery before FCM activation and physical delivery afterward. Green code gates, deployed server SHA, installed app version and observed phone results are separate entries in the handoff.

This investigation used pinned source, the lead's live observations and an isolated browser header test. It did not access the live server, inspect the owner's phone, execute a payment, approve a proof or send a push. The exact historical CSRF reason, effective profile switch, payout HTTP outcome, ticket bell row and physical delivery remain field checks with named owners and acceptance steps above.

## 6. Owner answers

Ismail, 25 November 2026:

- **Q1 = yes.** The lead may enable payout-method setup on the test server: first the DZD postal-account rehearsal (O4), then a France-only Stripe Connect onboarding rehearsal (O5). Payout execution stays off. Each switch change on the running server still gets its own OK.
- **Q2 = no (corrected by Ismail the same day).** CCP postal account with the full crossed cheque only, as recommended. No bank RIB rail and no F3 package for now.
- **Q3 = yes.** M3 as recommended: an optional "Other departures to Paris" browse result with "You would need to bring the parcel to Algiers". The sender arranges the first mile, and the original request is unchanged.
- **Q4 = both.** A1 offers the route alert after an empty two-city search **and** after posting (a request or a journey), each created only on confirmation.

Ismail, 26 November 2026:

- **Q5 · No currency conversion (new).** The traveler chooses how to be paid: euros, dinars or both. The sender may pay only in a currency the traveler accepts, and Wassla never converts money between the payment and the payout. Today the code still allows one conversion: a dinars-only traveler paid by card in euros (`apps/finance/payout_snapshots.py` `preflight`/`choose_method` convert at the admin rate). The payment options (`apps/finance/providers/__init__.py` `available_providers`) are also not filtered by the traveler's choice, so a euros-only traveler's sender is offered Chargily and refused only at checkout. A new package **C1** (planned by an Opus extra-high planner, money area) enforces this on the server, after F1 merges because both touch `payout_snapshots.py`. F2 then shows only the accepted options on the phone. EUR integer cents stay the canonical record. A dinar payment for a dinar payout uses one snapshotted rate on both sides.
  Ismail approved pausing deal funding when profiles or preference are missing, using the choice at
  checkout and capture, refunding incompatible collections on their original rail, refusing
  incompatible deposits, and using the deposit rate for a credited DZD balance. With Chargily intake
  disabled, DZD and Both leave the list of new payout choices. An existing funded instruction
  stays frozen. See [the C1 phase record](PHASE_C1_TRAVELER_CURRENCY.md).
