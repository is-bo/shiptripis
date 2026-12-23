# Phase AF: six faults of the staff console

Asked by Ismail on 2026-12-23, after the new console design (PR 266) listed them.

## What changed

1. **A stopped email job.** Trying it again gives its failed email a new set of tries, under a lock, so the email
   really goes out (`finance/operations.py`, one place for the job page, the selection of jobs and the AI helper).
   An email that did go out and whose receipt came late is marked sent, not sent twice. An email that is no longer
   valid (an expired code, a changed address) or older than 48 hours is refused, and the job page says so before
   anyone tries.
2. **Settings.** Every settings form carries the version it was opened on (`SettingsForm`). If a colleague saved in
   the meantime, nothing is saved and the page asks to reload. The check runs again under the lock. The staff API
   needs `expected_version` to activate a version.
3. **A person's activity.** Rewards, Boosts and totals need `view_finance_summary`, like the amounts of the same
   person's deliveries. The reward of a posted parcel still shows on the parcel's own page, as before.
4. **Old payouts.** The "Mark payout paid" form is removed with its code: `complete_manual_payout` refuses every
   payout. The page of an old payout says why nothing can be done there.
5. **Refund of a parcel that awaits approval.** The rule is now one function, `awaiting_approval_refusal`, asked by
   the refund itself, the payment page, the refund page and the AI helper.
6. **Largest Boost.** €500 instead of €1,000,000, as a new settings version (`core` 0014). A Boost already paid
   keeps its amount.

## Not changed

- An email that its provider refuses for good (a wrong address) still leaves its job "Done" after the second look,
  as before. It is listed under the emails that failed, and the job page now says "This email was not sent".
- The hard ceiling of the setting stays at €1,000,000, so older settings versions stay readable. The console has
  no form for this value.

## Tests that changed, and why

- Every test that saves settings now sends `expected_version`, as the page does.
- The job page test expected "Try again" to come second for a failed email. It comes first now, and second only
  when the email can no longer go out.
- `test_manual_payout_respects_currency_units...` is removed with the form it tested.
- The settings chain tests count one more seeded version; Boost tests that used €1,000,000 use €500.
