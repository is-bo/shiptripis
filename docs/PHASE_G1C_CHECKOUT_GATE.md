# G1-C checkout gate and payment screens

Brief [G1-C](handoff/builders/G1-C.md) and [loop-end plan](handoff/LOOP_END_PLAN.md#52-g1-guest-checkout-and-the-payment-attempt-briefs-g1-a-g1-b-g1-c).

## Checkout decision

`checkout_gate(CheckoutFacts)` in `apps/finance/services.py` returns the next action, any refusal,
and the corresponding screen state. The tap reads candidate attempts under the order lock.
The read paths pass the same facts and a single timestamp without taking a lock. The database
annotates attempts using `LIVE_CHECKOUT` and `HELD_PAYMENT` from `finance/models.py`. Owner
detail reuses the attempts it already prefetches. Guest and deposit reads fetch checkout candidates.

An owner's existing checkout can be resumed only on the rail the gate names. Opening, recovery,
settlement and replacement use the existing transaction and provider call boundaries. A hold
blocks new checkout and resumption. Payout preflight still runs in the write path before the
provider call.

The owner detail, deal payment and deposit summary send the gate's state. The web guest page
uses one neutral waiting message and a GET Check again button. The app consumes that same
page's JSON presentation via `GET /pay/guest/<token>?format=json`. Ready and waiting responses
reuse the guest payment allowlist. A previously issued link on a paid order receives only
`checkout_state: paid`, consistent with the existing browser acknowledgement. Inactive links
share a 404. Both representations share the browser page's throttle and private headers.
The existing payment API and checkout POSTs retain the uniform invalid-link refusal.

## Phone

`paymentOrderProvider(reference)` owns the order snapshot shared by checkout, deal and deposit
payment screens, and the sender's guest sheet. The route summaries supply references and route
metadata. `guestPaymentViewProvider(token)` owns the anonymous projection. Each tap outcome
invalidates its provider. A failed refresh retains the last successful state, displays a
localized warning and keeps payment actions disabled until a fresh read succeeds.

Both providers received older replies after newer replies in the widget tests. Riverpod
dropped the superseded results without a request counter. The owner and guest screens use
Wassla's existing status, button and layout components.

## Evidence

| Rule | Mechanism | Tests |
| --- | --- | --- |
| G-D. Account for every reported payment before collecting again | `finance/models.py` predicates, `reconcile_attempt`, the checkout gate, and the Finance disposition form | [G1-A evidence](PHASE_G1A_HELD_PAYMENTS.md#evidence), including red `7ab8fa4`. The checkout gate table exercises held and held-again alongside all ten other G1-A states. |
| G-E. Preserve checkout follow-up and job claim authority | `arm_outstanding_attempts`, `jobs._complete_run`, `_record_close_intent` | [G1-B evidence](PHASE_G1B_CHECKOUT_FOLLOW_UP.md#evidence), including red `1333f54`. |
| G-F. The read matches the tap at the same time | `checkout_gate`, used by `_checkout_step` and `next_checkout` | `test_checkout_gate.py` checks each G1-A row for each caller at a fixed time and checks the owner response, guest JSON and guest web message. Deposit summary tests cover held and cancelled orders. |
| G-F. A refusal supersedes earlier phone reads | The two Riverpod providers and tap invalidation | Red `749a85c` on both screens. `guest_pay_test.dart` and `phase_j7c_guest_payer_test.dart` check refused taps, reverse-order reads and failed refresh. `k5_polling_test.dart` checks lifecycle and polling. |
| G-F. A held payment remains visible without an offer to pay | Owner review state and the neutral guest wait | `checkout_screen_test.dart` renders the owner detail and deposit states. `phase_j7d_payment_result_test.dart` checks a hold after the provider return. Guest tests check ready, waiting, paid and inactive. |
| G-F. Paid acknowledgement preserves the guest boundary | Existing page route and response middleware | `test_checkout_gate.py` checks previously issued, replaced, expired and unknown links, the paid allowlist, private headers, legacy GETs and POST refusals. |

The browser retry regression now asserts a GET status check following a refusal. It still
asserts that the next checkout closes the first provider session. The Flutter polling fixtures
count the initial read and the refresh after checkout separately from the nine-read schedule.

## 360 px screenshots

| Surface | English | Arabic |
| --- | --- | --- |
| Owner payment section | [owner-en.png](screenshots/g1c/owner-en.png) | [owner-ar.png](screenshots/g1c/owner-ar.png) |
| Guest payment screen | [guest-en.png](screenshots/g1c/guest-en.png) | [guest-ar.png](screenshots/g1c/guest-ar.png) |
| Guest payment page | [guest-web-en.png](screenshots/g1c/guest-web-en.png) | [guest-web-ar.png](screenshots/g1c/guest-web-ar.png) |
| Finance held-payment form | [staff-en.png](screenshots/g1c/staff-en.png) | [staff-ar.png](screenshots/g1c/staff-ar.png) |

The Flutter screenshots use the production widgets and bundled fonts with local fixtures.
The browser captures use Django's rendered guest and staff views with a synthetic held payment
and a generic fixture reviewer label.
The public Arabic and Flutter Arabic views render RTL. The Finance console uses the
English-only form approved in G1-A for both browser language settings.
