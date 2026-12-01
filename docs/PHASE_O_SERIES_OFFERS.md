# O-series. Offer acceptance and price negotiation (O-01 to O-03)

Date: 2026-12-01. Branch `claude/project-thread-g2k67t`, one pull request into `main`.
Owner decisions of 2026-12-01, recorded in `docs/WASSLA_DISCOVERY_PRO_SPEC.md` section 23.
O-01 is **partly fixed**: the cases still blocked by payment rules are listed below for the payments
series.

## What was reported and what was found

| Item | Report | Found |
| --- | --- | --- |
| O-01 | Accepting an offer does nothing. | The server refused and the phone said only "Refresh" ("Actualiser"). On the live server (read-only check, 2026-12-01) there had been one negotiation: the sender offered EUR 14.00, the traveler countered EUR 15.00, and the sender's acceptance was refused with `payout_preference_required` because the traveler had never chosen a payout currency. The counter expired 6 hours later. Behind that refusal is a second one: the parcel's posting deposit was paid by card (Stripe, EUR), and no traveler can receive a card deposit today (see "Still blocked" below). |
| O-02 | Travelers cannot counteroffer. | The counter-offer exists and worked on the live server (the EUR 15.00 counter). Its button read "Counter" / "Contre-offre", which testers did not recognise as making a price. |
| O-03 | Consistent two-way negotiation. | Already built: a counter chain through `parent_offer`, one pending offer per negotiation, locked and idempotent acceptance, response deadlines, history, and competing negotiations expired at acceptance. |

The brief also assumed travelers send priced offers first and that offers carry alternative cities or
dates. Both conflict with owner decisions: the sender proposes first, and the parcel stays the single
source of truth (section 22). Neither was built.

## What changed

### Server

- One rule in `apps/matching/v1_services.py`: when payout profiles are on
  (`PAYOUT_PROFILES_ENABLED`), a traveler with no enabled `TravelerPayoutMethod` cannot counter, and no
  offer can be accepted for them, by either party. The refusal is 409 `payout_preference_required`,
  the code the finance preflight already uses, so the phone maps one code.
- The check runs in the locked counter and acceptance functions, after the idempotent replay of an
  accepted offer (a replay still returns its deal) and before any write.
- Only a payout currency is asked for. Bank details, the DZD profile review and a Stripe account are
  not required to counter or accept.
- The sender's first proposal and the sender's counters are never refused by this rule. With profiles
  off nothing changes.
- The deposit preflight at acceptance is unchanged. Its refusals (`funding_route_unavailable`,
  `payout_profiles_disabled`) now reach the phone as named notices.

### Phone

- Negotiation screen: a payment or fit refusal stays on the screen as a notice under the offer,
  scrolled into view, instead of a passing snackbar.

  | Code | Traveler sees | Sender sees |
  | --- | --- | --- |
  | `payout_preference_required` | "Choose how you'll be paid", with a button to the payout methods | The traveler has not chosen how to be paid yet; try later or choose another traveler |
  | `funding_route_unavailable` | Wassla cannot pay them for this parcel with their payout choice, with a button to the payout methods | Their deposit cannot pay this traveler; choose another traveler, or cancel and get the deposit back in full |
  | `payout_profiles_disabled` | Accepting is paused while payments are set up | Same |
  | `incompatible_candidate` | The server's reasons, as on "I can carry this" | Same |

- "Counter" is now "Propose another price" ("Proposer un autre prix", "اقتراح سعر آخر"). The sheet says
  the Wassla fee is added on top for the sender and never comes out of the traveler's amount.
- The sheet sends the price itself. A price under the minimum (`reward_below_minimum`) comes back into
  the field with the minimum ("Offer at least EUR 18.00") and the sheet stays open.
- The bare "Refresh" fallback for an unknown refusal is now "Reload this screen and try again." under
  "This has changed", everywhere in the app.

## Still blocked until the payments series

These acceptance cases are refused by the C1 payment rules, on purpose, and are left to the payments
series:

1. **A card deposit (Stripe, EUR) cannot be credited to any traveler while Stripe Connect is off in
   production.** A traveler paid in DZD is the wrong currency; a traveler paid in EUR needs a Stripe
   Connect account (`funding_route_unavailable` in both cases). The sender sees the notice and can
   cancel for a full deposit refund. Today the live server can accept an offer only when the deposit
   was paid with Chargily (DZD) and the traveler chose DZD.
2. **A deposit in one currency and a traveler paid in the other**, in either direction, is refused
   (`funding_route_unavailable`). The owner's future rule (a DZD deposit kept by Wassla against its fee
   while a EUR traveler is paid in full, and the sender never pays twice) is not built. Nothing in this
   package blocks it: offers stay in EUR and the deposit order keeps its own currency and rate.
3. **Without a deposit** (`after_acceptance` timing), the balance checkout runs the same preflight, so
   a EUR traveler without a Connect account is refused at payment in production, with the checkout's
   own message.
4. **Agreeing and being ready to pay are one step.** Acceptance credits the deposit, reserves the
   traveler's space for the payment grace (1 hour) and expires competing negotiations. Ismail chose to
   leave this as it is and decide it in the payments series.

## Judgment calls

- The traveler is asked for a currency at their own action (counter or accept), not when the sender
  proposes: the sender proposes first and must never be blocked by the traveler's setup.
- The sender's acceptance is also checked, so a deal is never created that the sender cannot pay
  (this matters when there is no deposit to credit).
- `offerCounter` keeps its value, because the history's status label for a countered offer uses it.

## Not done (named, not built)

- Push copy for a counter, decline or withdrawal stays the generic "Offer updated".
- The traveler learns about the missing currency when they tap, not before.
- The minimum is shown when a price is refused, not before sending.

## Checks

| Check | Result |
| --- | --- |
| New `apps/matching/tests/test_o01_payout_currency_gate.py` | 7 passed |
| `apps/matching/tests` | 397 passed |
| `apps/finance/tests/test_posting_deposit.py` | 33 passed |
| `apps/chat/tests/test_p3c_chat_photos.py` | 13 passed |
| `ruff check` on the touched backend files | clean |
| `flutter analyze` | no issues |
| New `mobile/test/o01_offer_refusal_test.dart` | 11 passed |
| Negotiation and copy tests (l12b, 8ff3, 8ff4, j61, j62, l11b, localisation, j11, j5) | all passed |
| Full `flutter test` on this Windows box | 1869 passed, 4 failed: source-scan tests in `s1a_session_core_test` and `s1b_member_boundary_test` comparing Windows paths and CRLF in files this package does not touch; CI on Linux is authoritative |

Existing tests whose setup changed (assertions untouched): `test_l3a_matching.py`,
`test_l4a_listed_price.py` and `test_p3c_chat_photos.py` now give their traveler a payout currency,
because their travelers counter or accept with profiles on. Phone tests that tapped `offerCounter`
now tap `offerProposeAnotherPrice`.

Who built it: DeepSeek wrote the code and tests from the lead's brief; the lead investigated, wrote
the brief and the copy, reviewed the diff and wrote this record.

## Screenshots (360 px, light)

`docs/screenshots/o-series/`: the traveler's payout-currency notice, the sender's deposit notice and
the counter sheet with the minimum, each in English and Arabic.
