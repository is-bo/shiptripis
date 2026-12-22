# Admin console phase 2 · Staff sign-in and recovery

The sign-in, authenticator and password recovery screens share a compact Wassla card. The login template extends Django's login and retains its form, error rendering, CSRF and onward destination. No new sign-in route, grant, database change or release step.

## Security review

* The member reset excludes staff (#226). The private console reset (#241) keeps a neutral request response, IP and address limits and the active staff check. Only the latest account-bound code can work, once within 30 minutes. It cannot replace an authenticator.
* The reset service serializes requests on the account and verifies under a code row lock. Validation precedes consumption. The password write, session invalidation, audit and security notice share a transaction. A failed audit rolls the change back. Neither the helper nor a member session acquires a new capability.
* Recovery does not sign anyone in. The next sign-in still encounters the second step. Existing refusal, lockout, recovery-code, enrolment and fresh confirmation branches remain. No money or ledger code changed.

## Evidence

Focused PostgreSQL tests covered `test_staff_recovery_views`, `test_l14_two_step`, `test_staff_recovery`, `test_sec_staff_member_routes` and `test_credential_writers` (94 passed). The login link test passed again after keeping Django's original form. Review used local synthetic Django pages and Playwright, with no outbound messages. Both self-hosted fonts loaded and the pages fit without horizontal overflow. Touch emulation at 360 and 390 px checked keyboard focus, 44 px controls and 16 px minimum text inputs. See the [dark authenticator](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/verify-360.png).

| Screen | Desktop | Narrow |
| --- | --- | --- |
| Previous sign-in | [1440 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/before-login-1440.png) | [390 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/before-login-390.png) |
| Sign in | [1440 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/login-1440.png) | [390 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/login-390.png) |
| Request a code | [1440 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/request-1440.png) | [390 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/request-390.png) |
| Neutral response | [1440 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/sent-1440.png) | [390 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/sent-390.png) |
| Set a new password | [1440 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/confirm-1440.png) | [390 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/confirm-390.png) |
| Invalid form | [1440 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/invalid-1440.png) | [390 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/invalid-390.png) |
| Authenticator | [1440 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/verify-1440.png) | [390 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/verify-390.png) |
| Recovery code | [1440 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/recovery-1440.png) | [390 px](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/admin-access/recovery-390.png) |

The private proxy, real mail delivery and device sign-in still require separate release checks. No live verification or activation.
