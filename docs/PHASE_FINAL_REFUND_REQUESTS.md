# Require a stable request ID for every staff refund

The two APIs, console and locked helper actions supply a UUID. The finance service refuses missing IDs and prevents duplicate refunds or duplicate creation audits on retries. A real retry of a failed refund is audited separately.

PR #184 passed every check including Schema drift. Tests cover concurrent requests, replay across both endpoints, malformed IDs, failed retries and the helper lock.
