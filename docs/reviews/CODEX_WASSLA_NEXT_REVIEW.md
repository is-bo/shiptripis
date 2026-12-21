# Review of `codex/wassla-next`

Date: 21 December 2026. Independent review, no code changed.

## 1. Verdict

**Ready after fixes.**

1. The work is solid: I followed the money, permissions, private files, sign-in and matching from end to end and found no way to lose money, charge twice or see someone else's data.
2. Two things need attention first: the current app (1.0.5) can no longer price or post a parcel once the new server is live, and parcels that already carry an old unpaid Boost can never be accepted by a traveler.
3. The other five points are small and can be fixed later, but decide before the merge whether the 119 MB of images should be in the repository (finding 7), because they cannot easily be taken out afterwards.

| Severity | Count |
| --- | --- |
| Blocker | 0 |
| High | 1 |
| Medium | 1 |
| Low | 5 |

## 2. What was reviewed

- Commit reviewed: `52a0a84737e8ba85340d28ac7a79adb8a2e91045` (tip of `codex/wassla-next`).
- Compared with `main` at `b2a77662da31dac1074ac4517f9d7d77811ee72d`: 31 commits, 1,245 files, of which 835 are images or other gallery files.
- Open pull requests into `codex/wassla-next`: **none**, so there are no "not merged yet" findings.
- Work already merged into the branch: pull requests 226 to 255. All their CI checks passed. The last commit, `52a0a84`, was pushed directly with no pull request, and GitHub lists no CI checks for it. It contains documentation and images only.

## 3. What was asked for

| | Request | Result | Evidence |
| --- | --- | --- | --- |
| A | Staff console redesign | **Done**, all 8 phases | Pull requests 247 to 255. No console page was removed and no permission was loosened. Several pages are now stricter about staff handling their own cases. |
| A | Staff "forgot password" | **Done** | Pull request 241. The code works once, a reset ends open sessions, and the authenticator is still required. |
| A | Member reset refuses staff | **Done** | Pull request 226. `accounts/views.py:366` excludes staff accounts, and a queued reset email is dropped if the account became staff in the meantime. |
| A | Cancel a payout | **Done** | Pull request 244. `finance/payout_manual.py:685` reverses the exact ledger entry. It covers manual payouts that never left the bank, not Stripe payouts. |
| B | Paid Boost | **Done**, except for old Boosts (finding 2) | Pull requests 227 and 228. Ranking changes only after a verified payment, and acceptance credits it once. |
| C | Categories, several products, private proof, approval, refund on rejection | **Done** | Pull requests 230 to 233 and 235. Proof files are staff-only and each opening is audited. Rejection refunds everything, fee included. Approval and proof are off for all 19 categories until staff turn them on. |
| D | Description, quantity, subcategory choices | **Done** | Pull requests 237 and 238. Search, matching and acceptance use one shared rule, `matching/compatibility.py:431`. |
| E | Immediate staff emails | **Done**, with a limit | Pull request 229. "Immediate" means a check every 5 minutes. Only Super Admins get it by default; other staff must switch it on (question 5). |
| F | Setup prompts | **Done** | Pull requests 234 and 243. Dismissible, at most one per account every 14 days on a device, never shown to guests. Nothing is saved without confirmation. |

Built but not on this list: refreshed place names (240), PDF bank documents (242), removal of unused code (245), and a gallery of proposed mobile designs (finding 7).

## 4. Findings, worst first

Backend paths are relative to `backend/monolith/apps/`.

### 1. High: app 1.0.5 cannot price or post a parcel on the new server

**Confirmed by test.**

- **Where:** `parcels/pricing_api.py:91`, `parcels/serializers.py:119`, and the release order in `docs/handoff/FINAL_PRE_REDESIGN_2026-12-20.md`.
- **What goes wrong:** the server now requires a `products` list. App 1.0.5 sends the old single category, weight and value instead.
- **Scenario:** the server is released first, as the release notes say. A sender with 1.0.5 fills in a parcel and asks for the price. The server answers 400, "products: This field is required". Creating the parcel fails the same way. The app cannot tell them to update, because neither the server nor the app has a minimum-version check.
- **Same cause, from reading the code:**
  - 1.0.5 can start a Boost but has no screen to pay for it.
  - A 1.0.5 trip that refuses "small box" is rejected as an unknown category (`trips/serializers.py:296`).
  - The new "awaiting approval" and "rejected" states show as unknown.
- **Suggested fix:** choose one.
  - Make the new app available before the server switches, and accept that 1.0.5 stops working. This fits the project rule that old apps need no support, but the release order must change.
  - Accept the old fields for a while and turn them into one product line.
  - Either way, a minimum-version check would help with every later change of this kind.

### 2. Medium: a parcel with an old unpaid Boost can never be accepted

**Confirmed by test.**

- **Where:** `finance/services.py:831` and `boosts/services.py:213`. No migration clears the old amounts.
- **What goes wrong:** on `main`, a Boost was saved on the parcel and paid later, at acceptance. The new code expects it to be paid already. The old amount stays on the parcel after the upgrade.
- **Scenario:** a published parcel has an old €10 Boost. After the upgrade it still ranks higher and still advertises the extra €10, but every acceptance is refused with "The Boost payment does not cover the bonus". If the Boost was set, removed and set again, acceptance crashes with a server error instead (`MultipleObjectsReturned`). The sender can no longer lower or remove the Boost. Raising it takes a payment, and the parcel still cannot be accepted. The only way out is to cancel the parcel, which starts a full refund.
- **Impact:** no money is lost, because cancelling returns it. Only parcels posted and boosted before the upgrade are affected.
- **Suggested fix:** add a one-time migration that resets the Boost amount and ranking to zero on open parcels with no paid Boost. If the test data will be wiped at release, that solves it too.

### 3. Low: a sender can declare €0 for any product

**Confirmed by reading the code.**

- **Where:** `mobile/lib/features/requests/product_editor.dart:315` and `:341`, and `parcels/products.py:62`.
- **What goes wrong:** app 1.0.5 allowed a zero value for documents only. The new product form allows it for everything. The server has never refused it.
- **Scenario:** a sender declares a phone at €0. If it is lost, staff open the dispute and see a declared value of €0.
- **Suggested fix:** require more than €0 on the server for every line that is not an envelope, and show the same message in the app.

### 4. Low: internal category codes can appear on the trip screen

**Confirmed by reading the code.**

- **Where:** `mobile/lib/features/journeys/journey_detail_screen.dart:1848` and `journey_route_draft.dart:167`.
- **What goes wrong:** until the category list has loaded, or if it fails to load, the screen shows the raw code instead of the translated name.
- **Scenario:** a traveler using Arabic opens their trip on a slow connection and sees `dry_food` in the middle of an Arabic sentence.
- **Suggested fix:** show a loading line until the names arrive, and leave out names that cannot be translated.

### 5. Low: staff lose what they typed when a new two-step code is needed

**Confirmed by reading the code.**

- **Where:** `admin_panel/console_catalogue.py:935` and `:1021`, and `admin_panel/console_manual_payout.py:349`.
- **What goes wrong:** the check for a recent code (10 minutes) runs only when the form is sent. The person is sent to enter a code and returns to an empty form.
- **Scenario:** a staff member spends 12 minutes writing a new category in three languages, presses Save, enters a code and has to type everything again.
- **Suggested fix:** ask for the code when the form is opened, or keep the typed values and restore them.

### 6. Low: the quantity limit is over two billion

**Confirmed by reading the code.**

- **Where:** `parcels/products.py:33` and the `parcelQuantityRange` text in all three languages.
- **What goes wrong:** the limit is the database's technical maximum, and the app shows it to senders: "Enter a whole number from 1 to 2,147,483,647".
- **Scenario:** a typing mistake such as 11111111 shirts is accepted and frozen on the parcel. The price is not affected, because weight and value are entered as totals.
- **Suggested fix:** choose a sensible limit, for example 999, on the server and in the text.

### 7. Low: 119 MB of images added to the code repository

**Confirmed.**

- **Where:** `docs/mobile-ux/` (429 files) and `docs/screenshots/` (409 files).
- **What goes wrong:** every copy of the repository has to download them. `docs/mobile-ux/` also shows proposed mobile designs that are not built and were not on the request list. It arrived in the direct commit `52a0a84`, without a pull request. Because the repository is public, so are these plans.
- **Scenario:** someone opens the gallery and takes a proposed screen for the real app.
- **Suggested fix:** decide whether the gallery belongs here before the merge. After the merge, the files stay in the history of `main` even if they are deleted later.

## 5. Questions for the owner

1. **After a payout is cancelled, is the traveler still owed the money?** Today, yes. The amount goes back to "owed", and staff can pay it again. The console says so. Is that what you want?
2. **Can a paid Boost be lowered or refunded?** Today it can only be increased. It is refunded only with the whole parcel: when the sender cancels, when nobody takes it, or through a cancellation or dispute settlement. The specification records this as your decision of 18 December 2026. Do you confirm it?
3. **Does app 1.0.5 have to keep working?** Your review request says yes. The project rules say old apps need no support. Your answer decides the fix for finding 1.
4. **Should the traveler see the product description?** Today only the sender and the staff reviewer see it. The traveler sees the category, quantity and weight.
5. **Who should get immediate staff emails?** Today it is on for Super Admins. Other staff get urgent emails and a daily summary unless they change the setting.
6. **Should staff be able to open a product proof during a later dispute?** Today they can open it only while the parcel is waiting for approval.
7. **Which categories need approval or proof at launch?** Today none do, medicine and perfumes included. Senders only see a warning for those two.

## 6. Checks run, and what was not checked

**Run on this commit**

| Check | Result |
| --- | --- |
| Full backend test suite, 5,575 tests on PostgreSQL 16 | 5,574 passed, 1 failed on timing (explained below) |
| Migrations on an empty database | Pass |
| Migrations on a database holding an old-style parcel and trip | Pass, but the old Boost amount stays (finding 2) |
| Missing migrations, database contract drift | None |
| Python lint, Go vet and the new Go email test | Pass |
| Request bodies of app 1.0.5 | Refused (finding 1) |
| Translations, 2,400 texts in English, French and Arabic | None missing |
| Secrets in the added text files | None found |

The one failure is `finance/tests/test_f1_setup_freeze.py:302`, which sends two payout-setup requests at the same moment. It passed 3 times out of 3 on its own and failed once in 21 repeats when I overloaded the machine. In both cases the server refuses the second request, and only the error message differs. The code and the test are the same on `main`, so this work did not cause it and it is not counted as a finding.

I found no test that was skipped or weakened to pass. The tests that disappeared were rewritten for the new "pay first" and "products" rules. No test covers findings 1 and 2.

**Not checked**

- The app was not run. Flutter is not installed here, so the app was reviewed by reading the code. Its tests passed in CI on the merged pull requests.
- Arabic, dark mode and small phones were not seen in the app itself. The pull requests describe 360 px checks in all three languages, but the only captures of the current app in the repository are 18 English ones, and none shows the new product form. I looked at a few console captures at 360 and 390 px, and they were fine.
- No real payment, payout, webhook, email or push message was sent. Payment providers were simulated.
- The live server, its settings and its private network were not touched. The migrations were not tried on a copy of the live database.
- Deliveries already accepted before the upgrade, with a payment still due, were not tested.
- There was no load test. Lists were checked for paging and repeated queries by reading the code and the existing query-count tests.
- The generated Go database code was not regenerated here. CI does this.
- The 835 images and gallery files were not all opened to look for personal data. The 18 captures of the current app and the few console captures I opened use made-up names.
