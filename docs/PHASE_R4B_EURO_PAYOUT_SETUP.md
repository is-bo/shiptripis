# Euro payment before Stripe payout setup

A traveler who has chosen EUR can accept a price and the sender can pay before Stripe onboarding. The payment still needs a compatible funding source. Any connected account must pass the existing environment check.

Funding records the original empty instruction with `payout_setup_required`. The existing initial setup process attaches the ready account once. Delivery, protection, dispute and execution checks still apply. Dinar settlement is unchanged.

The cross-currency deposit tests cover both acceptance directions, checkout and funding, repeated setup reconciliation before delivery, and rejection of a mismatched account. The two tests that expected refusal now exercise Ismail's 4 December decision. The unused app message is removed with the recipient and route fixes.
