# Review paid parcels before publication

The sender pays the whole fixed price first. When a product needs approval, staff review the whole parcel once. Until approval, travelers cannot see the parcel or its photo, including through a direct invitation. A pending request cannot be matched, promoted with a Boost, or included in a route alert.

## Catalogue and checkout

Category approval defaults to off. A child inherits its parent’s setting unless the child explicitly sets it on or off. The categories endpoint returns the effective boolean on each node. Select the child’s value when a child is chosen. If any selected product needs review, the parcel needs review.

The draft quote, private creation result, sender’s parcel list and detail, pricing and posting order detail include `requires_approval`. Show the requirement before checkout. The server stores the flag when posting and checks the selected categories under lock again at checkout and capture. A new requirement can add a review. Clearing a category flag cannot remove a review already required for this parcel. A paid request keeps its recorded requirement, so use its status to decide what the sender can do.

| Event | Request status | Sender’s next step |
| --- | --- | --- |
| Created | `awaiting_deposit` | Pay the full price. |
| Payment confirmed, no review | `open` | Find a traveler. |
| Payment confirmed, review required | `pending_approval` | Settlement shows `await_approval`. Wait for the decision or cancel for a full refund. |
| Staff approve | `open` | The existing payment stands. Publication and route alerts start once. |
| Staff reject | `rejected` | Settlement shows `refund`. Read `payment.order_status` on pricing to follow the return. |

## Operations and refunds

Open **Paid parcels awaiting approval** in the staff work list. A fully paid case is urgent immediately and uses the existing work email preferences. Emails contain queue counts and waiting times. Staff with `manage_requests` can decide another sender’s case after signing in with the console’s second step. The server checks authority again under lock and records the reviewer, internal reason, tracking reference and state change. The helper cannot submit decisions.

A rejection starts a refund of all applied captures including fees. Each refund uses its original provider amount, including dinars. Chargily still needs staff settlement. A separate staff refund of the applied payment is blocked while approval is pending. Sender cancellation, expiry and review take the same request lock first. An unsettled refund still blocks account deletion and protects the parcel media.

The usual seven-day choice after a missed deadline applies while waiting. An extension keeps the paid price and the review. Staff cannot approve a parcel past its deadline. Without an extension or cancellation, the expiry job refunds it in full.

## Verification

Focused PostgreSQL tests cover child overrides, flag changes, private reads, payment replay, matching, expiry, extension, refunds, role revocation, self-review, work emails and localized notifications. Concurrent tests race rejection against approval, cancellation and expiry. The schema contract was refreshed from PostgreSQL 16. The staff console uses English for both browser locales. The list scrolls horizontally on a narrow screen.

| Staff screen at 360 px | English locale | Arabic locale |
| --- | --- | --- |
| Queue | [Queue](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-approval/queue-en.png) | [Queue](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-approval/queue-ar.png) |
| Decision | [Review](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-approval/review-en.png) | [Review](https://github.com/is-bo/shiptripis/blob/20e2eb4d09fdf1f8bd1bfcf9e38bbd24d0899c4f/docs/screenshots/parcel-approval/review-ar.png) |
