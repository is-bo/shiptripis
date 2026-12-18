# Member password reset (2026-12-18)

The app treats staff addresses like unknown addresses. Within the existing rate limits,
`POST /api/auth/password/reset/request` returns an empty 202 and creates no code or email.
`POST /api/auth/password/reset/confirm` gives the same 400 response as an unknown address.
At the limit, the same 429 challenge responses apply whether or not a second code was supplied.

Both views lock the member's account row before issuing or checking a code. If promotion wins
the lock, neither step can proceed. The outbox checks the current staff flag before opening
queued reset codes or the extra email challenges. An email already handed to the provider
cannot be recalled, but its code cannot change a staff password.

Members still use the existing password writer, session revocation and security notification.
Staff self-service recovery belongs to the console work. No migration or configuration change.

## Checks

Six new cases compare responses and check that no staff code, challenge or password change
slips through. They cover active, inactive, banned and superuser accounts, promotion with a
live code, and promotion with both email proofs. The existing admin password race test now
has a second signed-in administrator reset the password through the technical admin form.
It verifies the second write succeeded and retains every session and password assertion.

A separate local PostgreSQL exercise held a promotion open in one transaction. A second
connection waited for that transaction on each endpoint, then returned 202 for the request
and 400 for confirmation with no new message or credential change. Ruff, the migration
check and the generated helper instructions check passed.
