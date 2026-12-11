# Account verification and staff access

Verification consumes one valid email code, including when the email address is already verified. Per-address sign-in and reset budgets use hashed normalized addresses alongside existing network limits.

Role changes, disabling access and invitations require a reason in the service, console and staff APIs. Disabling a staff member or taking away permissions revokes existing sessions and helper keys inside the transaction. Re-enabling the account does not restore them. The audit records each reason and the counts. Invitation replacement applies the same reason to both decisions. A pending invitation cannot restore access or replace a staff role.

The account and staff tests exercise limits, expired and reused codes, revocation, re-enabling, reasons, invitation replacement and self-protection. The helper key migration adds a choice without changing SQL columns.
