# F2 payout screens and order payment

F2 implements the [phone brief](WASSLA_PHONE_TEST_2_PLAN.md#f2--make-payout-history-and-method-setup-usable-on-the-phone)
using the [F1 setup contract](PHASE_F1_PAYOUT_AVAILABILITY.md),
[C1 order payment contract](PHASE_C1_TRAVELER_CURRENCY.md) and
[G1-C checkout gate](PHASE_G1C_CHECKOUT_GATE.md). The changes are in Flutter and this phase record.

## Traveler screens

Profile keeps a history entry and a methods entry. History can open with setup switched off.
It requests 30 rows at a time from the authenticated payout list and uses the server's next-page
marker. Retry resumes at the failed page, overlapping row IDs are deduplicated, and the sign-in
boundary discards both loaded rows and pending requests. Tapping a row opens its public reference
on the owner-only detail endpoint. Amounts, payout status, the funded rail and any frozen rate
come from the server.

A detail action can open the matching EUR section or the DZD profile form. A saved destination
stays attached to its payout. The payout detail continues to report server state after setup.

Methods shows the server's role, email, setup and rail availability. The choice list uses
`setup.preference_options` and keeps the saved choice visible when it becomes unavailable.
When DZD intake is off, fresh DZD setup is hidden. A saved DZD choice or profile stays visible,
including any action the server still allows for that method.
Legal-country selection uses the open country list. Initial EUR setup saves the declaration when
needed and then opens a fresh hosted link. Resume and account management also request fresh
links. On return, the app requests Stripe readiness refresh and reads the method summary.

The DZD form captures the displayed revision and submits the six approved fields, including the
crossed-cheque photo. A refused upload preserves the form. A revision refusal refreshes before
the traveler can submit again. Cheque submission shows review progress. Agreeing to DZD is a
separate preference action that preserves an accepted EUR choice. Only the returned CCP and
RIP endings are shown. Approval of the profile and settlement of a payout have distinct UI states.

## Payer screens

Order checkout uses the server's rail list, pay amount and exchange rate. An empty list stays
empty and the owner sees a localized explanation from a safe reason code. The guest sees a
generic unavailable state. Resume goes through the authenticated checkout endpoint and a
refused attempt refreshes the order. Hosted URLs in attempt history are ignored.

The owner can offer guest sharing when an order rail supports it and the link read reports
`can_create`. An existing link can still be opened for status and, when permitted, revocation.
The guest surface continues to omit the member bearer and private order data.

## Evidence

| Rule | Targeted verification |
| --- | --- |
| History empty and initial retry, next-page retry and deduplication | `phase8fh6b_payout_screens_test.dart` |
| Account switch during page two and cheque form disposal at sign-out | `s1b_member_boundary_test.dart` uses the real member boundary and asserts the old request is cancelled |
| Detail opens EUR resume or DZD setup/replacement | `phase8fh6b_payout_screens_test.dart` exercises the named routes |
| Profiles off, role, email, Connect off, empty countries and DZD intake off | `phase8fh6b_payout_screens_test.dart` uses F1 response fixtures |
| Country declaration, hosted link and pending readiness after return | `phase8fh6b_payout_screens_test.dart` checks wire fields and the readiness call |
| Fresh and EUR-only DZD setup, masked review, upload failure, revision conflict and retry | `phase8fh6b_payout_screens_test.dart` uses the real repository over a fake API |
| Server settlement amounts, empty rail list, 409 refresh, resume and guest link gate | `phase8fc_payment_rails_test.dart`, `phase_j7c_guest_payer_test.dart`, `guest_pay_test.dart` and `checkout_screen_test.dart` |
| Checkout results and payout tracking references | `phase_j7d_payment_result_test.dart` and `l11b_tracking_number_test.dart` |
| Red runs | At base `7c3bb7f`, the new tests failed on missing setup-off guidance, visible EUR choices with no countries, and absent page-two controls. The C1 tests also failed on missing safe reason copy, a share entry despite `can_create: false`, and no entry to manage an existing link. |
| DZD intake off | At `7f0d75f`, the new fresh-profile test still found the DZD setup card. The corrected screen hides it while the saved-profile test keeps the disabled saved choice, masked endings and allowed management action. |
| Local UI matrix | `f2_payout_evidence_test.dart` renders the real widgets at 360 logical pixels with bundled fonts. English, French and Arabic passed in both brightness modes. |

The S1 cheque test now supplies the F1 methods response and opens the labeled gallery action.
Its member-switch and network assertions are preserved. The J93 validation tests now mount
with an eligible F1 response and keep all five field checks in each language. The J3 sheet test
now supplies C1's link state and `can_create`, keeps its sharing assertions, and checks link creation.

## 360 px screenshots

| Surface | English | Arabic |
| --- | --- | --- |
| History with next page | [English](screenshots/f2/history-en-light.png) | [Arabic](screenshots/f2/history-ar-light.png) |
| History empty | [English](screenshots/f2/history-empty-en-light.png) | [Arabic](screenshots/f2/history-empty-ar-light.png) |
| Next-page retry | [English](screenshots/f2/history-page-retry-en-light.png) | [Arabic](screenshots/f2/history-page-retry-ar-light.png) |
| DZD payout detail | [English](screenshots/f2/detail-manual_dzd-en-light.png) | [Arabic](screenshots/f2/detail-manual_dzd-ar-light.png) |
| EUR payout detail | [English](screenshots/f2/detail-stripe_eur-en-light.png) | [Arabic](screenshots/f2/detail-stripe_eur-ar-light.png) |
| Methods and saved preference | [English](screenshots/f2/methods-en-light.png) | [Arabic](screenshots/f2/methods-ar-light.png) |
| Setup switched off | [English](screenshots/f2/methods-off-en-light.png) | [Arabic](screenshots/f2/methods-off-ar-light.png) |
| Traveler role required | [English](screenshots/f2/methods-role-en-light.png) | [Arabic](screenshots/f2/methods-role-ar-light.png) |
| Email confirmation required | [English](screenshots/f2/methods-email-en-light.png) | [Arabic](screenshots/f2/methods-email-ar-light.png) |
| No open legal country | [English](screenshots/f2/methods-no-countries-en-light.png) | [Arabic](screenshots/f2/methods-no-countries-ar-light.png) |
| Connect and DZD intake off | [English](screenshots/f2/methods-rails-off-en-light.png) | [Arabic](screenshots/f2/methods-rails-off-ar-light.png) |
| Saved DZD profile with intake off | [English](screenshots/f2/methods-saved-dzd-off-en-light.png) | [Arabic](screenshots/f2/methods-saved-dzd-off-ar-light.png) |
| Legal country picker | [English](screenshots/f2/legal-country-en-light.png) | [Arabic](screenshots/f2/legal-country-ar-light.png) |
| Stripe returned, verification pending | [English](screenshots/f2/eur-pending-en-light.png) | [Arabic](screenshots/f2/eur-pending-ar-light.png) |
| Cheque review and separate consent | [English](screenshots/f2/dzd-review-and-consent-en-light.png) | [Arabic](screenshots/f2/dzd-review-and-consent-ar-light.png) |
| Approved masked DZD method | [English](screenshots/f2/dzd-approved-en-light.png) | [Arabic](screenshots/f2/dzd-approved-ar-light.png) |
| CCP field with keyboard inset | [English](screenshots/f2/dzd-form-keyboard-en-light.png) | [Arabic](screenshots/f2/dzd-form-keyboard-ar-light.png) |
| Crossed-cheque upload and submission | [English](screenshots/f2/dzd-form-cheque-en-light.png) | [Arabic](screenshots/f2/dzd-form-cheque-ar-light.png) |
| Owner order with no rail | [English](screenshots/f2/owner-no-rails-en-light.png) | [Arabic](screenshots/f2/owner-no-rails-ar-light.png) |
| Guest link with no rail | [English](screenshots/f2/guest-no-rails-en-light.png) | [Arabic](screenshots/f2/guest-no-rails-ar-light.png) |

The captures use synthetic local data. The Flutter test models an open keyboard with a focused
field and a simulated keyboard inset. Actual camera/gallery upload is part of O4 after its own
approval.

To regenerate the evidence, run
`flutter test --dart-define=F2_SCREENSHOTS=true test/f2_payout_evidence_test.dart` from `mobile/`.
The French and dark captures are written to `mobile/.dart_tool/f2-evidence/`.
