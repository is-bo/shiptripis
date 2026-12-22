# Staff password recovery · 19 December 2026

**Forgot password?** on the private console sign-in page opens three English screens.
The existing admin network boundary covers all three. Anonymous visitors can reach
these exact paths. A signed-in staff member still passes the usual two-step gate.
The [public member reset](../PHASE_MEMBER_PASSWORD_RESET.md) continues to exclude staff.

| Screen | 390 px | 1440 px |
| --- | --- | --- |
| Request a code | [Phone](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/staff-recovery/request-390.png) | [Desktop](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/staff-recovery/request-1440.png) |
| Check email | [Phone](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/staff-recovery/sent-390.png) | [Desktop](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/staff-recovery/sent-1440.png) |
| Choose a password | [Phone](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/staff-recovery/confirm-390.png) | [Desktop](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/staff-recovery/confirm-1440.png) |

For valid email input the request always leads to the same notice. Only one unambiguous,
active, unbanned staff account can receive a code. The newest eight-digit code works once
for 30 minutes. It is bound to that staff account, email and session credentials. The
encrypted outbox checks those facts again before opening the code. It uses the existing
transactional email switch, activation window and retry limits.

Each 15-minute window allows three requests per address and ten per IP. Confirmation
allows ten per address and twenty per IP, with the existing per-code attempt limit.
The production proxy must continue to replace the incoming forwarded address at the edge.
A cache outage blocks both operations. A delivery outage must never disclose an account.

After proof and Django password validation, the password write, code consumption, session
revocation, audit and English security notice commit together. The operator signs in again
with the authenticator. A lost authenticator still needs the separate Super Admin process.

Focused PostgreSQL checks passed for recovery, two-step access, member sign-in and password
writers. Two simultaneous uses of one code produced one reset, one refusal, one audit and
one notice. Audit failure rolled back the reset. No migration or new setting is needed.
Verify the private proxy, transactional mail and worker readiness at the next approved
release. No live checks or delivery were performed. The broader console redesign is pending.
