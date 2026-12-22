# Paid Boost server handoff, 2026-12-18

PR #228 targets `codex/wassla-next` alongside mobile PR #227.
[The phase record](../PHASE_PAID_BOOST.md) describes the contract and checks.

- Reopen the same pending order for a retry. Show the paid total until server confirmation.
  Refresh the request and offers after success. A provider refusal leaves the paid total intact.
- Use the remaining provider refund from pricing. Never assume gross payments are refundable.
  An unmatched refund returns each capture. Dinar returns still require a staff member.
- Test with simulated providers. Full CI including schema drift is required before merge.
  No schema changes or deployment. No live payment calls.
